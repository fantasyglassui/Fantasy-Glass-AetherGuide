// Shared routes (src/routes.js). Run: node --test test/
import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";
import { checkSubmission } from "../src/routes.js";

function kv() {
  const m = new Map();
  return {
    m,
    get: async (k) => (m.has(k) ? m.get(k).v : null),
    put: async (k, v, o = {}) => { m.set(k, { v, meta: o.metadata }); },
    delete: async (k) => { m.delete(k); },
    list: async ({ prefix }) => ({ keys: [...m.keys()].filter((k) => k.startsWith(prefix)).map((name) => ({ name, metadata: m.get(name).meta })), list_complete: true }),
  };
}
import fs from "node:fs";
// A real route, as the add-on exports it (see ag2.test.mjs).
const ROUTE = fs.readFileSync(new URL("./ag2_cases.txt", import.meta.url), "utf8").split("\n").find((l) => l.includes("test_tricky"));
const good = { title: "My Duskwood loop", author: "Dusty", faction: "Alliance", levels: "20-30", description: "Fast loop", route: ROUTE };
const call = (env, path, body, method = "POST", ip = "1.2.3.4") => worker.fetch(new Request("https://dl.example" + path, {
  method, headers: { "Content-Type": "application/json", "CF-Connecting-IP": ip }, body: body ? JSON.stringify(body) : undefined }), env);

test("a submission needs a title, name, faction, levels and an AG2 route", () => {
  assert.equal(checkSubmission(good)[1], null);
  assert.match(checkSubmission({ ...good, title: "x" })[1], /title/);
  assert.match(checkSubmission({ ...good, author: "" })[1], /name/);
  assert.match(checkSubmission({ ...good, faction: "Scourge" })[1], /Alliance, Horde/);
  assert.match(checkSubmission({ ...good, levels: "30-20" })[1], /Levels/);
  assert.match(checkSubmission({ ...good, route: "return os.exit()" })[1], /AG2/);
  assert.match(checkSubmission({ ...good, route: "AG2:ab:" + "x".repeat(210 * 1024) })[1], /too long/);
  assert.match(checkSubmission({ ...good, route: "AG2:1a2b3c4d:m2:s5:title" })[1], /wouldn't load that route \(Invalid AG2 checksum\)/);
  assert.match(checkSubmission({ ...good, route: ROUTE.slice(0, -5) })[1], /wouldn't load/, "a route cut short is refused");
  assert.equal(checkSubmission(good)[0].steps, 4, "the step count is kept for the listing");
  assert.equal(checkSubmission({ ...good, title: "  a\u0000b   c  " })[0].title, "a b c");
});

test("submitted routes wait for approval; approved ones are listed and served", async () => {
  const env = { DOWNLOADS: kv(), NEWS_ADMIN_TOKEN: "secret" };
  const r = await (await call(env, "/routes/submit", good)).json();
  assert.equal(r.ok, true);
  let list = await (await call(env, "/routes", null, "GET")).json();
  assert.equal(list.routes.length, 0, "not shown before approval");
  assert.equal((await call(env, "/routes/admin", { token: "wrong", action: "list" })).status, 401);
  const admin = await (await call(env, "/routes/admin", { token: "secret", action: "list" })).json();
  assert.equal(admin.pending.length, 1);
  assert.equal((await call(env, "/routes/admin", { token: "secret", action: "approve", id: r.id })).status, 200);
  list = await (await call(env, "/routes", null, "GET")).json();
  assert.equal(list.routes.length, 1);
  assert.equal(list.routes[0].title, "My Duskwood loop");
  assert.equal(list.routes[0].route, undefined, "the list doesn't carry the route itself");
  const text = await (await call(env, `/routes/route?id=${r.id}`, null, "GET")).text();
  assert.equal(text, ROUTE);
});

test("route of the month, rejecting and removing", async () => {
  const env = { DOWNLOADS: kv(), ROUTES_ADMIN_TOKEN: "own", NEWS_ADMIN_TOKEN: "news" };
  const a = await (await call(env, "/routes/submit", good)).json();
  const b = await (await call(env, "/routes/submit", { ...good, title: "Second" })).json();
  assert.equal((await call(env, "/routes/admin", { token: "news", action: "list" })).status, 401, "own token wins");
  assert.equal((await call(env, "/routes/admin", { token: "own", action: "feature", id: a.id })).status, 404, "approve first");
  await call(env, "/routes/admin", { token: "own", action: "approve", id: a.id });
  await call(env, "/routes/admin", { token: "own", action: "feature", id: a.id });
  let list = await (await call(env, "/routes", null, "GET")).json();
  assert.equal(list.featured.id, a.id);
  assert.match(list.featured.month, /^\d{4}-\d{2}$/);
  await call(env, "/routes/admin", { token: "own", action: "reject", id: b.id });
  assert.equal((await (await call(env, "/routes/admin", { token: "own", action: "list" })).json()).pending.length, 0);
  await call(env, "/routes/admin", { token: "own", action: "remove", id: a.id });
  list = await (await call(env, "/routes", null, "GET")).json();
  assert.equal(list.routes.length, 0);
  assert.equal(list.featured, null);
});

test("bots and floods", async () => {
  const env = { DOWNLOADS: kv(), NEWS_ADMIN_TOKEN: "secret" };
  assert.equal((await (await call(env, "/routes/submit", { ...good, website: "spam" })).json()).ok, true);
  assert.equal([...env.DOWNLOADS.m.keys()].filter((k) => k.startsWith("route:pending:")).length, 0, "honeypot drops it");
  for (let i = 0; i < 5; i++) await call(env, "/routes/submit", good, "POST", "9.9.9.9");
  assert.equal((await call(env, "/routes/submit", good, "POST", "9.9.9.9")).status, 429);
});
