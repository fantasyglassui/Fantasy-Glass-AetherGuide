// Community corrections (src/corrections.js). Run: node --test test/
import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";
import { checkCorrection } from "../src/corrections.js";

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
const good = { guide: "campaign_alliance_westfall_12_20", guideTitle: "Westfall, Redridge & Darkshore (12-20)", step: "42",
               reason: "place", what: "The arrow points into the lake, the quest giver is at Sentinel Hill.", fix: "Sentinel Hill tower" };
const REPORTS = "AetherGuide step reports (1), v4.5.0\n#1 2026-12-10 06:00 v4.5.0 [place] | campaign_alliance_westfall_12_20 step 42 | map 1436 52.0,47.0 Westfall";
const call = (env, path, body, method = "POST", ip = "1.2.3.4") => worker.fetch(new Request("https://dl.example" + path, {
  method, headers: { "Content-Type": "application/json", "CF-Connecting-IP": ip }, body: body ? JSON.stringify(body) : undefined }), env);

test("a correction needs a guide, a reason and a few words, or pasted /ag report text", () => {
  assert.equal(checkCorrection(good)[1], null);
  assert.equal(checkCorrection(good)[0].step, 42);
  assert.match(checkCorrection({ ...good, guide: "", guideTitle: "" })[1], /guide/);
  assert.match(checkCorrection({ ...good, reason: "lol" })[1], /what's wrong/);
  assert.match(checkCorrection({ ...good, what: "bad" })[1], /few words/);
  assert.match(checkCorrection({ ...good, step: "twelve" })[1], /step number/);
  assert.match(checkCorrection({ ...good, guide: "../../etc" })[1], /from the list/);
  assert.equal(checkCorrection({ reports: REPORTS })[1], null, "pasted reports are enough on their own");
  assert.equal(checkCorrection({ reports: REPORTS })[0].reason, "reports");
  assert.match(checkCorrection({ reports: "hello there" })[1], /doesn't look like/);
  assert.match(checkCorrection({ reports: REPORTS + "x".repeat(21 * 1024) })[1], /20 KB/);
  assert.equal(checkCorrection({ ...good, what: "  a\u0000b   c is  wrong here " })[0].what, "a b c is wrong here");
  assert.equal(checkCorrection({ ...good, step: "" })[0].step, null, "the step number is optional");
});

test("corrections wait for review; confirmed and fixed ones are listed without private text", async () => {
  const env = { DOWNLOADS: kv(), NEWS_ADMIN_TOKEN: "secret" };
  const r = await (await call(env, "/corrections/submit", { ...good, reports: REPORTS, author: "Dusty" })).json();
  assert.equal(r.ok, true);
  let list = await (await call(env, "/corrections", null, "GET")).json();
  assert.equal(list.items.length, 0, "not shown before review");
  assert.equal((await call(env, "/corrections/admin", { token: "nope", action: "list" })).status, 401);
  const admin = await (await call(env, "/corrections/admin", { token: "secret", action: "list" })).json();
  assert.equal(admin.pending.length, 1);
  assert.equal(admin.pending[0].reports, REPORTS, "the owner sees the pasted reports");

  assert.equal((await call(env, "/corrections/admin", { token: "secret", action: "confirm", id: r.id, reply: "Moving it to the tower." })).status, 200);
  list = await (await call(env, "/corrections", null, "GET")).json();
  assert.equal(list.counts.confirmed, 1);
  const item = list.items[0];
  assert.equal(item.status, "confirmed");
  assert.equal(item.reply, "Moving it to the tower.");
  assert.equal(item.reports, undefined, "pasted reports stay private");
  assert.equal(item.author, undefined, "the name stays private");

  assert.equal((await call(env, "/corrections/admin", { token: "secret", action: "fixed", id: r.id, version: "soon" })).status, 400);
  assert.equal((await call(env, "/corrections/admin", { token: "secret", action: "fixed", id: r.id, version: "4.5.1" })).status, 200);
  list = await (await call(env, "/corrections", null, "GET")).json();
  assert.deepEqual(list.counts, { confirmed: 0, fixed: 1 });
  assert.equal(list.items[0].version, "4.5.1");

  assert.equal((await call(env, "/corrections/admin", { token: "secret", action: "remove", id: r.id })).status, 200);
  assert.equal((await (await call(env, "/corrections", null, "GET")).json()).items.length, 0);
});

test("rejected corrections are dropped, bots are ignored and one visitor can't flood it", async () => {
  const env = { DOWNLOADS: kv(), CORRECTIONS_ADMIN_TOKEN: "own" };
  const r = await (await call(env, "/corrections/submit", good)).json();
  assert.equal((await call(env, "/corrections/admin", { token: "own", action: "reject", id: r.id })).status, 200);
  assert.equal((await (await call(env, "/corrections/admin", { token: "own", action: "list" })).json()).pending.length, 0);

  const bot = await (await call(env, "/corrections/submit", { ...good, website: "spam.example" })).json();
  assert.equal(bot.ok, true);
  assert.equal([...env.DOWNLOADS.m.keys()].filter((k) => k.startsWith("corr:pending:")).length, 0, "the hidden field catches bots");

  for (let i = 0; i < 9; i++) assert.equal((await call(env, "/corrections/submit", good, "POST", "9.9.9.9")).status, 200);
  assert.equal((await call(env, "/corrections/submit", good, "POST", "9.9.9.9")).status, 200);
  assert.equal((await call(env, "/corrections/submit", good, "POST", "9.9.9.9")).status, 429);
  assert.equal((await call(env, "/corrections/submit", good, "POST", "8.8.8.8")).status, 200, "other visitors aren't affected");
});

test("corrections answer the website's preflight and refuse other methods", async () => {
  const env = { DOWNLOADS: kv() };
  const pre = await call(env, "/corrections/submit", null, "OPTIONS");
  assert.equal(pre.status, 204);
  assert.equal(pre.headers.get("Access-Control-Allow-Origin"), "*");
  assert.equal((await call(env, "/corrections/submit", null, "GET")).status, 405);
  assert.equal((await call({}, "/corrections", null, "GET")).status, 503);
});
