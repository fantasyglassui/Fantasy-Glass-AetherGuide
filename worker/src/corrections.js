// Community corrections: players say where a guide step is wrong (a waypoint,
// the quest, the order or the text). The owner looks at each one; confirmed
// ones are listed on the website with what happened to them.
//
//   GET  /corrections                 -> { counts, items: [...] } confirmed and fixed corrections, newest first (anyone)
//   POST /corrections/submit          -> JSON { guide, guideTitle, step, reason, what, fix, reports, author, website }
//                                        queues it for review
//   POST /corrections/admin           -> JSON { token, action, id, version, reply } with action
//                                        list | confirm | fixed | reject | remove
//                                        (token: CORRECTIONS_ADMIN_TOKEN, or NEWS_ADMIN_TOKEN if that isn't set)
//
// Storage (the DOWNLOADS KV namespace):
//   corr:pending:<id>   waiting for review    { id, guide, guideTitle, step, reason, what, fix, reports, author, at }
//   corr:ok:<id>        confirmed or fixed    (same record + status, version, reply; listing metadata holds the short public part)
//
// Nothing here changes a guide: the owner fixes the step in the route data and
// marks the correction fixed with the version the fix ships in. No e-mail or
// other contact detail is asked for or kept; the visitor's IP is only used,
// for an hour, to limit how many corrections one visitor can send.

const PER_IP = 10;                       // corrections per visitor per hour
const MAX_REPORTS = 20 * 1024;           // pasted /ag report show text
export const REASONS = {
  place: "Wrong place",
  offered: "Quest not offered",
  cant: "Already done or can't do",
  order: "Wrong order",
  text: "Text is wrong",
  other: "Something else",
};

function json(status, body) {
  return new Response(status === 204 ? null : JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "Content-Type",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    },
  });
}

function clean(v, max) {
  return String(v == null ? "" : v).replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, max);
}

// Keeps line breaks (for pasted reports), drops other control characters.
function cleanBlock(v, max) {
  return String(v == null ? "" : v).replace(/\r\n?/g, "\n").replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, " ").trim().slice(0, max);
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

// What a correction must look like; returns [record, null] or [null, problem].
export function checkCorrection(body) {
  body = body || {};
  const reports = cleanBlock(body.reports, MAX_REPORTS + 1);
  const guide = clean(body.guide, 80);
  const guideTitle = clean(body.guideTitle, 100);
  const reason = Object.hasOwn(REASONS, body.reason) ? body.reason : null;
  const what = clean(body.what, 600);
  const fix = clean(body.fix, 400);
  const author = clean(body.author, 40);
  const stepRaw = String(body.step == null ? "" : body.step).trim();
  const step = stepRaw === "" ? null : (/^\d{1,4}$/.test(stepRaw) ? parseInt(stepRaw, 10) : NaN);

  if (reports.length > MAX_REPORTS) return [null, "That's more report text than fits here (20 KB at most). Send the newest few."];
  const hasReports = reports !== "";
  if (hasReports && !/AetherGuide step reports|#\d+ \d{4}-\d\d-\d\d/.test(reports)) {
    return [null, "The pasted text doesn't look like /ag report show. Copy the whole window it opens, or leave that box empty and fill in the form."];
  }
  if (!hasReports) {
    if (!guide && !guideTitle) return [null, "Pick the guide the step is in."];
    if (!reason) return [null, "Pick what's wrong with the step."];
    if (what.length < 10) return [null, "Say what's wrong in a few words (10 characters or more)."];
  }
  if (Number.isNaN(step) || (step !== null && (step < 1 || step > 9999))) return [null, "The step number is the number on the tracker, like 12."];
  if (guide && !/^[a-z0-9_]{3,80}$/.test(guide)) return [null, "Pick the guide from the list."];
  return [{ guide, guideTitle, step, reason: reason || (hasReports ? "reports" : null), what, fix, reports, author }, null];
}

// The public part, small enough for KV list metadata (1 KB).
function publicPart(rec) {
  return {
    id: rec.id, guideTitle: rec.guideTitle || rec.guide || "", step: rec.step, reason: rec.reason,
    what: String(rec.what || "").slice(0, 300), status: rec.status, version: rec.version || "",
    reply: String(rec.reply || "").slice(0, 200), at: rec.at, done: rec.done || "",
  };
}

async function overLimit(kv, key, max) {
  const n = parseInt((await kv.get(key)) || "0", 10);
  if (n >= max) return true;
  await kv.put(key, String(n + 1), { expirationTtl: 3600 });
  return false;
}

async function listKeys(kv, prefix, full) {
  const out = [];
  let cursor;
  do {
    const page = await kv.list({ prefix, cursor });
    for (const k of page.keys || []) {
      if (full) {
        const rec = JSON.parse((await kv.get(k.name)) || "null");
        if (rec) out.push(rec);
      } else if (k.metadata) out.push(k.metadata);
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return out;
}

async function store(kv, rec) {
  await kv.put(`corr:ok:${rec.id}`, JSON.stringify(rec), { metadata: publicPart(rec) });
}

export async function corrections(request, url, env, now = new Date()) {
  const kv = env.DOWNLOADS;
  if (request.method === "OPTIONS") return json(204, {});
  if (!kv) return json(503, { error: "Corrections aren't set up yet." });
  const path = url.pathname;

  if (request.method === "GET" && path === "/corrections") {
    const items = (await listKeys(kv, "corr:ok:", false))
      .sort((a, b) => String(b.done || b.at).localeCompare(String(a.done || a.at)));
    const counts = { confirmed: items.filter((i) => i.status === "confirmed").length, fixed: items.filter((i) => i.status === "fixed").length };
    return json(200, { counts, items });
  }
  if (request.method !== "POST") return json(405, { error: "Method not allowed" });
  const body = await request.json().catch(() => null);

  if (path === "/corrections/submit") {
    if (body && body.website) return json(200, { ok: true });           // a bot filled the hidden field
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    if (await overLimit(kv, `corr-ip:${ip}`, PER_IP)) {
      return json(429, { error: "That's a lot of corrections in a short time. Thank you! Try again in an hour." });
    }
    const [rec, problem] = checkCorrection(body);
    if (problem) return json(400, { error: problem });
    const full = { id: newId(), ...rec, at: now.toISOString() };
    await kv.put(`corr:pending:${full.id}`, JSON.stringify(full));
    return json(200, { ok: true, id: full.id });
  }

  if (path === "/corrections/admin") {
    const token = env.CORRECTIONS_ADMIN_TOKEN || env.NEWS_ADMIN_TOKEN;
    if (!token || !sameText(body && body.token, token)) return json(401, { error: "Wrong admin token." });
    const action = body && body.action;
    if (action === "list") {
      const pending = (await listKeys(kv, "corr:pending:", true)).sort((a, b) => String(a.at).localeCompare(String(b.at)));
      const done = (await listKeys(kv, "corr:ok:", true)).sort((a, b) => String(b.at).localeCompare(String(a.at)));
      return json(200, { pending, done });
    }
    const id = String((body && body.id) || "");
    if (!/^[a-z0-9]{6,20}$/.test(id)) return json(400, { error: "No correction id." });
    const reply = clean(body && body.reply, 200);
    if (action === "confirm" || action === "fixed") {
      let rec = JSON.parse((await kv.get(`corr:pending:${id}`)) || "null");
      const wasPending = !!rec;
      rec = rec || JSON.parse((await kv.get(`corr:ok:${id}`)) || "null");
      if (!rec) return json(404, { error: "No correction with that id." });
      rec.status = action === "fixed" ? "fixed" : "confirmed";
      if (action === "fixed") {
        const version = clean(body && body.version, 20);
        if (!/^\d+\.\d+(\.\d+)?$/.test(version)) return json(400, { error: "Give the version the fix is in, like 4.5.1." });
        rec.version = version;
        rec.done = now.toISOString();
      }
      if (reply) rec.reply = reply;
      await store(kv, rec);
      if (wasPending) await kv.delete(`corr:pending:${id}`);
      return json(200, { ok: true });
    }
    if (action === "reject") { await kv.delete(`corr:pending:${id}`); return json(200, { ok: true }); }
    if (action === "remove") { await kv.delete(`corr:ok:${id}`); return json(200, { ok: true }); }
    return json(400, { error: "Unknown action." });
  }
  return json(404, { error: "Not found" });
}
