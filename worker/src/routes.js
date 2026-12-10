// Shared routes: players post routes they made with the route editor; the
// owner approves them before they're shown. One approved route can be the
// route of the month.
//
//   GET  /routes                -> { featured, routes: [...] } approved routes, newest first (anyone)
//   GET  /routes/route?id=<id>  -> the route's AG2 string, as text (anyone, approved routes only)
//   POST /routes/submit         -> JSON { title, author, faction, levels, description, route, website }
//                                  queues it for approval
//   POST /routes/admin          -> JSON { token, action, id } with action
//                                  list | approve | reject | remove | feature | unfeature
//                                  (token: ROUTES_ADMIN_TOKEN, or NEWS_ADMIN_TOKEN if that isn't set)
//
// Storage (the DOWNLOADS KV namespace):
//   route:pending:<id>   waiting for approval    { id, title, author, faction, levels, description, route, at }
//   route:ok:<id>        approved (same record; listing metadata holds everything but the route)
//   route:featured       { id, month }
//
// The site (site/routes.html, site/routes-admin.html) calls these from its own
// origin, so the answers carry CORS headers. Nothing here runs the route: it's
// stored and handed back as text, and the add-on's importer checks it (AG2's
// checksum and its typed, bounded decoder).

import { parseGuide } from "./ag2.js";

const MAX_ROUTE = 200 * 1024;     // bytes; a whole 12-60 campaign export is far smaller
const PER_IP = 5;                 // submissions per visitor per hour
const FACTIONS = ["Alliance", "Horde", "Both"];

function json(status, body, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "Content-Type",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS", ...extra,
    },
  });
}

function clean(v, max) {
  return String(v == null ? "" : v).replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, max);
}

function sameText(a, b) {
  a = String(a || ""); b = String(b || "");
  if (!a || a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

function newId() {
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  return [...bytes].map((b) => b.toString(36).padStart(2, "0")).join("").slice(0, 12);
}

// What a submission must look like; returns [record, null] or [null, problem].
export function checkSubmission(body) {
  const title = clean(body && body.title, 80);
  const author = clean(body && body.author, 40);
  const description = clean(body && body.description, 600);
  const faction = FACTIONS.includes(body && body.faction) ? body.faction : null;
  const lv = String((body && body.levels) || "").match(/^\s*(\d{1,2})\s*-\s*(\d{1,2})\s*$/);
  const route = String((body && body.route) || "").trim();
  if (title.length < 3) return [null, "Give the route a title (3 characters or more)."];
  if (!author) return [null, "Add the name to credit (your character or Discord name)."];
  if (!faction) return [null, "Pick Alliance, Horde or both."];
  if (!lv || +lv[1] < 1 || +lv[2] > 60 || +lv[1] > +lv[2]) return [null, "Levels look like 12-20, from 1 to 60."];
  if (!/^AG2:[0-9A-Fa-f]+:/.test(route)) return [null, "Paste the route as the route editor exports it: it starts with AG2:."];
  if (route.length > MAX_ROUTE) return [null, "That route is too long to share here (200 KB at most)."];
  // The same checks the add-on's importer makes (src/ag2.js), so a broken
  // route is turned away here rather than by the player who downloads it.
  let guide;
  try { guide = parseGuide(route); } catch (e) {
    return [null, `The add-on wouldn't load that route (${e.message}). Export it again from the route editor and paste all of it.`];
  }
  return [{ title, author, faction, levels: `${+lv[1]}-${+lv[2]}`, description, route, steps: guide.steps.length }, null];
}

function meta(rec) {
  const { route, ...rest } = rec;
  return { ...rest, size: route.length };
}

async function overLimit(kv, key, max) {
  const n = parseInt((await kv.get(key)) || "0", 10);
  if (n >= max) return true;
  await kv.put(key, String(n + 1), { expirationTtl: 3600 });
  return false;
}

async function listApproved(kv) {
  const out = [];
  let cursor;
  do {
    const page = await kv.list({ prefix: "route:ok:", cursor });
    for (const k of page.keys || []) if (k.metadata) out.push(k.metadata);
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return out.sort((a, b) => String(b.at).localeCompare(String(a.at)));
}

async function listPending(kv) {
  const out = [];
  let cursor;
  do {
    const page = await kv.list({ prefix: "route:pending:", cursor });
    for (const k of page.keys || []) {
      const rec = JSON.parse((await kv.get(k.name)) || "null");
      if (rec) out.push(rec);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return out.sort((a, b) => String(a.at).localeCompare(String(b.at)));
}

export async function sharedRoutes(request, url, env, now = new Date()) {
  const kv = env.DOWNLOADS;
  if (request.method === "OPTIONS") return json(204, {});
  if (!kv) return json(503, { error: "Shared routes aren't set up yet." });
  const path = url.pathname;

  if (request.method === "GET" && path === "/routes") {
    const routes = await listApproved(kv);
    const featured = JSON.parse((await kv.get("route:featured")) || "null");
    const f = featured && routes.find((r) => r.id === featured.id);
    return json(200, { featured: f ? { ...f, month: featured.month } : null, routes });
  }
  if (request.method === "GET" && path === "/routes/route") {
    const id = String(url.searchParams.get("id") || "");
    const rec = /^[a-z0-9]{6,20}$/.test(id) ? JSON.parse((await kv.get(`route:ok:${id}`)) || "null") : null;
    if (!rec) return json(404, { error: "No shared route with that id." });
    return new Response(rec.route, { headers: { "Content-Type": "text/plain; charset=utf-8", "Access-Control-Allow-Origin": "*" } });
  }
  if (request.method !== "POST") return json(405, { error: "Method not allowed" });
  const body = await request.json().catch(() => null);

  if (path === "/routes/submit") {
    if (body && body.website) return json(200, { ok: true });          // a bot filled the hidden field
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    if (await overLimit(kv, `routes-ip:${ip}`, PER_IP)) {
      return json(429, { error: "That's a lot of routes in a short time. Try again in an hour." });
    }
    const [rec, problem] = checkSubmission(body);
    if (problem) return json(400, { error: problem });
    const full = { id: newId(), ...rec, at: now.toISOString() };
    await kv.put(`route:pending:${full.id}`, JSON.stringify(full));
    return json(200, { ok: true, id: full.id });
  }

  if (path === "/routes/admin") {
    const token = env.ROUTES_ADMIN_TOKEN || env.NEWS_ADMIN_TOKEN;
    if (!token || !sameText(body && body.token, token)) return json(401, { error: "Wrong admin token." });
    const id = String((body && body.id) || "");
    const action = body && body.action;
    if (action === "list") {
      return json(200, { pending: await listPending(kv), approved: await listApproved(kv),
                         featured: JSON.parse((await kv.get("route:featured")) || "null") });
    }
    if (!/^[a-z0-9]{6,20}$/.test(id)) return json(400, { error: "No route id." });
    if (action === "approve") {
      const rec = JSON.parse((await kv.get(`route:pending:${id}`)) || "null");
      if (!rec) return json(404, { error: "Not waiting for approval." });
      await kv.put(`route:ok:${id}`, JSON.stringify(rec), { metadata: meta(rec) });
      await kv.delete(`route:pending:${id}`);
      return json(200, { ok: true });
    }
    if (action === "reject") { await kv.delete(`route:pending:${id}`); return json(200, { ok: true }); }
    if (action === "remove") {
      await kv.delete(`route:ok:${id}`);
      const f = JSON.parse((await kv.get("route:featured")) || "null");
      if (f && f.id === id) await kv.delete("route:featured");
      return json(200, { ok: true });
    }
    if (action === "feature") {
      if (!(await kv.get(`route:ok:${id}`))) return json(404, { error: "Approve the route first." });
      await kv.put("route:featured", JSON.stringify({ id, month: now.toISOString().slice(0, 7) }));
      return json(200, { ok: true });
    }
    if (action === "unfeature") { await kv.delete("route:featured"); return json(200, { ok: true }); }
    return json(400, { error: "Unknown action." });
  }
  return json(404, { error: "Not found" });
}
