// Tests for "Vote on what's next" (worker/src/votes.js), with Stripe stubbed out.
// Run with the rest: node --test worker/test/worker.test.mjs (which imports this file).
import { test } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";
import { extractCode } from "../src/votes.js";
import { POLLS, pollOpen } from "../src/polls.js";

const SITE = "https://aetherguide.example";
const POLL = POLLS[0];
const DURING = new Date((Date.parse(POLL.opens) + Date.parse(POLL.closes)) / 2);
const A = "cs_test_buyeraaaaaaaaaaaa";
const B = "cs_test_buyerbbbbbbbbbbbb";
const A2 = "cs_test_buyeraaaaasecond";   // a second purchase by buyer A

// Purchases Stripe knows about, by purchase code.
const SESSIONS = {
  [A]: { payment_status: "paid", payment_link: "plink_123", customer_details: { email: "Ann@Example.com" } },
  [A2]: { payment_status: "paid", payment_link: "plink_123", customer_details: { email: "ann@example.com" } },
  [B]: { payment_status: "paid", payment_link: "plink_123", customer_details: { email: "bob@example.com" } },
  cs_test_unpaidxxxxxxxxxxx: { payment_status: "unpaid", payment_link: "plink_123", customer_details: { email: "c@example.com" } },
  cs_test_refundedxxxxxxxxx: { payment_status: "paid", payment_link: "plink_123", payment_intent: { latest_charge: { refunded: true } } },
  cs_test_otherproductxxxxx: { payment_status: "paid", payment_link: "plink_999", customer_details: { email: "d@example.com" } },
};

function kv() {
  const m = new Map();
  return {
    m,
    get: async (k) => (m.has(k) ? m.get(k).value : null),
    put: async (k, value, opts = {}) => { m.set(k, { value, metadata: opts.metadata || null }); },
    // Pages of two, to exercise the cursor.
    list: async ({ prefix = "", cursor } = {}) => {
      const names = [...m.keys()].filter((k) => k.startsWith(prefix)).sort();
      const start = cursor ? parseInt(cursor, 10) : 0;
      const keys = names.slice(start, start + 2).map((name) => ({ name, metadata: m.get(name).metadata }));
      const done = start + 2 >= names.length;
      return { keys, list_complete: done, cursor: done ? undefined : String(start + 2) };
    },
  };
}

function stubStripe() {
  const calls = [];
  globalThis.fetch = async (url) => {
    calls.push(String(url));
    const m = String(url).match(/checkout\/sessions\/([^?]+)/);
    const s = m && SESSIONS[decodeURIComponent(m[1])];
    return s ? new Response(JSON.stringify(s), { status: 200 }) : new Response("{}", { status: 404 });
  };
  return calls;
}

const baseEnv = () => ({
  STRIPE_SECRET_KEY: "rk_test_x",
  PAYMENT_LINK_ID: "plink_123",
  SITE_URL: SITE + "/",
  VOTES: kv(),
});

// The real POLLS dates may be in the past or future when these tests run, so
// pin the clock inside the poll's open window.
const RealDate = Date;
function atTime(when, fn) {
  return async () => {
    globalThis.Date = class extends RealDate {
      constructor(...a) { if (a.length) super(...a); else super(when.getTime()); }
      static now() { return when.getTime(); }
    };
    try { await fn(); } finally { globalThis.Date = RealDate; }
  };
}

function vote(env, fields, { origin = SITE, ip = "1.2.3.4" } = {}) {
  const headers = { "Content-Type": "application/json", "CF-Connecting-IP": ip };
  if (origin) headers.Origin = origin;
  return worker.fetch(new Request("https://dl.example/vote", {
    method: "POST", headers, body: JSON.stringify({ poll: POLL.id, ...fields }),
  }), env);
}
const totals = async (env, q = "") => (await worker.fetch(new Request(`https://dl.example/votes${q}`), env)).json();
const count = (poll, id) => poll.options.find((o) => o.id === id).votes;

test("the poll config is well formed", () => {
  const ids = new Set();
  for (const p of POLLS) {
    assert.ok(/^[a-z0-9-]+$/.test(p.id), p.id);
    assert.ok(!ids.has(p.id), `two polls called ${p.id}`);
    ids.add(p.id);
    assert.ok(p.question && p.options.length >= 2);
    assert.equal(new Set(p.options.map((o) => o.id)).size, p.options.length, `${p.id} has two options with one id`);
    assert.ok(Date.parse(p.opens) < Date.parse(p.closes), `${p.id} closes before it opens`);
  }
  assert.equal(pollOpen(POLL, DURING), true);
  assert.equal(pollOpen(POLL, new Date(Date.parse(POLL.closes) + 1)), false);
});

test("the purchase code is found in a pasted download link", () => {
  assert.equal(extractCode(`https://dl.example/download?session_id=${A}`), A);
  assert.equal(extractCode(`  ${A}  `), A);
  assert.equal(extractCode("ann@example.com"), null);
  assert.equal(extractCode(""), null);
});

test("a buyer votes and the totals show it", atTime(DURING, async () => {
  stubStripe();
  const env = baseEnv();
  const res = await vote(env, { option: "speed", code: `https://dl.example/download?session_id=${A}` });
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), SITE);
  const body = await res.json();
  assert.equal(body.ok, true);
  assert.match(body.message, /Speed route/);
  assert.equal(count(body.poll, "speed"), 1);
  assert.equal(body.poll.total, 1);
  const t = await totals(env);
  assert.equal(count(t.polls[0], "speed"), 1);
  // No email in the stored key.
  for (const k of env.VOTES.m.keys()) assert.doesNotMatch(k, /example\.com/);
}));

test("one vote per buyer: voting again changes it, and a second purchase doesn't add one", atTime(DURING, async () => {
  stubStripe();
  const env = baseEnv();
  await vote(env, { option: "speed", code: A });
  await vote(env, { option: "speed", code: A });
  let body = await (await vote(env, { option: "dungeons", code: A })).json();
  assert.equal(body.changed, true);
  body = await (await vote(env, { option: "dungeons", code: A2 })).json();   // same email, other purchase
  await vote(env, { option: "hardcore", code: B });
  const t = (await totals(env)).polls[0];
  assert.equal(count(t, "speed"), 0);
  assert.equal(count(t, "dungeons"), 1);
  assert.equal(count(t, "hardcore"), 1);
  assert.equal(t.total, 2);
}));

test("only paid, unrefunded pack purchases can vote", atTime(DURING, async () => {
  const calls = stubStripe();
  const env = baseEnv();
  const cases = [
    ["cs_test_unpaidxxxxxxxxxxx", 403, "unpaid"],
    ["cs_test_refundedxxxxxxxxx", 403, "refunded"],
    ["cs_test_otherproductxxxxx", 403, "not-a-pack"],
    ["cs_test_nobodyboughtthis1", 403, "not-found"],
  ];
  for (const [code, status, error] of cases) {
    const res = await vote(env, { option: "speed", code });
    assert.equal(res.status, status, code);
    assert.equal((await res.json()).error, error, code);
  }
  const before = calls.length;
  const res = await vote(env, { option: "speed", code: "ann@example.com" });   // an email alone proves nothing
  assert.equal(res.status, 400);
  assert.equal(calls.length, before, "a bad code never reaches Stripe");
  assert.equal((await totals(env)).polls[0].total, 0);
}));

test("bad polls, options and bodies are refused", atTime(DURING, async () => {
  stubStripe();
  const env = baseEnv();
  assert.equal((await vote(env, { option: "nope", code: A })).status, 400);
  assert.equal((await vote(env, { poll: "no-such-poll", option: "speed", code: A })).status, 404);
  const res = await worker.fetch(new Request("https://dl.example/vote", {
    method: "POST", headers: { Origin: SITE }, body: "not json",
  }), env);
  assert.equal(res.status, 400);
  assert.equal((await totals(env)).polls[0].total, 0);
}));

test("a closed poll takes no votes but still shows its results", atTime(new Date(Date.parse(POLL.closes) + 1000), async () => {
  stubStripe();
  const env = baseEnv();
  const res = await vote(env, { option: "speed", code: A });
  assert.equal(res.status, 409);
  const t = (await totals(env, `?poll=${POLL.id}`)).polls[0];
  assert.equal(t.open, false);
  assert.equal(t.id, POLL.id);
}));

test("votes from other websites are refused; the site's preflight is allowed", atTime(DURING, async () => {
  stubStripe();
  const env = baseEnv();
  assert.equal((await vote(env, { option: "speed", code: A }, { origin: "https://evil.example" })).status, 403);
  const ok = await worker.fetch(new Request("https://dl.example/vote", { method: "OPTIONS", headers: { Origin: SITE } }), env);
  assert.equal(ok.status, 204);
  assert.equal(ok.headers.get("Access-Control-Allow-Origin"), SITE);
  assert.match(ok.headers.get("Access-Control-Allow-Methods"), /POST/);
  const bad = await worker.fetch(new Request("https://dl.example/vote", { method: "OPTIONS", headers: { Origin: "https://evil.example" } }), env);
  assert.equal(bad.status, 403);
}));

test("vote attempts are rate limited per visitor", atTime(DURING, async () => {
  stubStripe();
  const env = { ...baseEnv(), DOWNLOADS: kv() };
  for (let i = 0; i < 20; i++) await vote(env, { option: "speed", code: A }, { ip: "5.5.5.5" });
  const res = await vote(env, { option: "speed", code: A }, { ip: "5.5.5.5" });
  assert.equal(res.status, 429);
}));

test("totals are readable by anyone; other methods are refused", atTime(DURING, async () => {
  stubStripe();
  const env = baseEnv();
  const res = await worker.fetch(new Request("https://dl.example/votes", { headers: { Origin: "https://anywhere.example" } }), env);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Access-Control-Allow-Origin"), "*");
  assert.equal((await res.json()).polls[0].options.length, POLL.options.length);
  assert.equal((await worker.fetch(new Request("https://dl.example/votes?poll=nope"), env)).status, 404);
  assert.equal((await worker.fetch(new Request("https://dl.example/vote"), env)).status, 405);
  assert.equal((await worker.fetch(new Request("https://dl.example/votes", { method: "POST" }), env)).status, 405);
}));

test("voting says so when no store is set up", atTime(DURING, async () => {
  stubStripe();
  const env = { ...baseEnv(), VOTES: undefined };
  const res = await vote(env, { option: "speed", code: A });
  assert.equal(res.status, 503);
  const t = (await totals(env)).polls[0];
  assert.equal(t.total, 0);
}));

test("Stripe being down gives a JSON error, not a crash", atTime(DURING, async () => {
  globalThis.fetch = async () => new Response("down", { status: 500 });
  const res = await vote(baseEnv(), { option: "speed", code: A });
  assert.equal(res.status, 502);
  assert.equal((await res.json()).error, "unavailable");
}));

test("the download page links to the vote page with the code after the #", async () => {
  globalThis.fetch = async (url) => {
    if (String(url).startsWith("https://api.stripe.com/")) return new Response(JSON.stringify(SESSIONS[A]), { status: 200 });
    if (String(url).endsWith("/releases/latest")) return new Response(JSON.stringify({ tag_name: "v2.0.0", assets: [{ name: "AetherGuide_Campaign-v2.0.0.zip", url: "x" }] }), { status: 200 });
    return new Response("unexpected", { status: 500 });
  };
  const html = await (await worker.fetch(new Request(`https://dl.example/download?session_id=${A}`), { ...baseEnv(), GH_REPO: "o/r" })).text();
  assert.match(html, new RegExp(`href="${SITE}/vote\\.html#code=${A}"`));
});
