// Tests for the download Worker with Stripe and GitHub stubbed out.
// Run: node --test worker/test/worker.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import worker, { recordDownload, verifyStripeSignature } from "../src/index.js";
import { createHmac } from "node:crypto";

const env = {
  STRIPE_SECRET_KEY: "rk_test_x",
  GITHUB_TOKEN: "ghp_x",
  GH_REPO: "fantasyglassui/Fantasy-Glass-AetherGuide-Campaign",
  PAYMENT_LINK_ID: "plink_123",
  SITE_URL: "https://example.com",
  SUPPORT_EMAIL: "help@example.com",
};
const GOOD = "cs_test_abcdefghijklmnop";

function stub({ session, sessionStatus = 200, assetStatus = 302 } = {}) {
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    calls.push({ url: String(url), init });
    if (String(url).startsWith("https://api.stripe.com/")) {
      return new Response(JSON.stringify(session || {}), { status: sessionStatus });
    }
    if (String(url).endsWith("/releases/latest")) {
      return new Response(JSON.stringify({
        tag_name: "v1.15.0",
        assets: [
          { name: "notes.txt", url: "https://api.github.com/assets/1" },
          { name: "AetherGuide_Campaign-v1.15.0.zip", url: "https://api.github.com/assets/2" },
        ],
      }), { status: 200 });
    }
    if (String(url) === "https://api.github.com/assets/2") {
      return new Response(null, { status: assetStatus, headers: { Location: "https://objects.example/signed.zip" } });
    }
    return new Response("unexpected", { status: 500 });
  };
  return calls;
}
const get = (path) => worker.fetch(new Request("https://dl.example" + path), env);
const paid = { payment_status: "paid", payment_link: "plink_123", customer_details: { email: "buyer@example.com" } };

test("paid session shows the download page with the version", async () => {
  stub({ session: paid });
  const res = await get(`/download?session_id=${GOOD}`);
  assert.equal(res.status, 200);
  const html = await res.text();
  assert.match(html, /v1\.15\.0/);
  assert.match(html, new RegExp(`/file\\?session_id=${GOOD}`));
  assert.match(html, /buyer@example\.com/);
});

test("file route redirects to the signed asset URL without leaking the token", async () => {
  const calls = stub({ session: paid });
  const res = await get(`/file?session_id=${GOOD}`);
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("Location"), "https://objects.example/signed.zip");
  const assetCall = calls.find((c) => c.url === "https://api.github.com/assets/2");
  assert.equal(assetCall.init.redirect, "manual");
  assert.equal(assetCall.init.headers.Accept, "application/octet-stream");
});

test("unpaid session is refused", async () => {
  stub({ session: { ...paid, payment_status: "unpaid" } });
  const res = await get(`/file?session_id=${GOOD}`);
  assert.equal(res.status, 402);
});

test("refunded purchase can no longer download", async () => {
  const calls = stub({ session: { ...paid, payment_intent: { latest_charge: { refunded: true, disputed: false } } } });
  const res = await get(`/file?session_id=${GOOD}`);
  assert.equal(res.status, 410);
  assert.match(calls[0].url, /expand\[\]=payment_intent\.latest_charge/);
});

test("disputed purchase can no longer download", async () => {
  stub({ session: { ...paid, payment_intent: { latest_charge: { refunded: false, disputed: true } } } });
  const res = await get(`/download?session_id=${GOOD}`);
  assert.equal(res.status, 410);
});

test("paid purchase with a normal charge still downloads", async () => {
  stub({ session: { ...paid, payment_intent: { latest_charge: { refunded: false, disputed: false } } } });
  const res = await get(`/file?session_id=${GOOD}`);
  assert.equal(res.status, 302);
});

test("session from another payment link is refused", async () => {
  stub({ session: { ...paid, payment_link: "plink_other" } });
  const res = await get(`/download?session_id=${GOOD}`);
  assert.equal(res.status, 403);
});

test("malformed session id never reaches Stripe", async () => {
  const calls = stub({ session: paid });
  for (const bad of ["", "abc", "cs_test_<script>", "cs_live_../../x"]) {
    const res = await get(`/download?session_id=${encodeURIComponent(bad)}`);
    assert.equal(res.status, 400, `for "${bad}"`);
  }
  assert.equal(calls.length, 0);
});

test("unknown session gives a not-found page", async () => {
  stub({ sessionStatus: 404 });
  const res = await get(`/download?session_id=${GOOD}`);
  assert.equal(res.status, 404);
  assert.match(await res.text(), /help@example\.com/);
});

test("Stripe outage gives a friendly error, not a crash", async () => {
  stub({ sessionStatus: 500 });
  const res = await get(`/download?session_id=${GOOD}`);
  assert.equal(res.status, 502);
});

test("only GET is allowed", async () => {
  stub({ session: paid });
  const res = await worker.fetch(new Request(`https://dl.example/file?session_id=${GOOD}`, { method: "POST" }), env);
  assert.equal(res.status, 405);
});

function memoryKV() {
  const m = new Map();
  return { m, get: async (k) => (m.has(k) ? m.get(k) : null), put: async (k, v) => { m.set(k, v); } };
}

test("a download is recorded by purchase and by email", async () => {
  stub({ session: paid });
  const kv = memoryKV();
  const res = await worker.fetch(new Request(`https://dl.example/file?session_id=${GOOD}`), { ...env, DOWNLOADS: kv });
  assert.equal(res.status, 302);
  const rec = JSON.parse(kv.m.get(`session:${GOOD}`));
  assert.equal(rec.email, "buyer@example.com");
  assert.equal(rec.count, 1);
  assert.deepEqual(rec.versions, ["v1.15.0"]);
  assert.deepEqual(JSON.parse(kv.m.get("email:buyer@example.com")), [GOOD]);
});

test("later downloads keep the first download time and count up", async () => {
  const kv = memoryKV();
  const e = { DOWNLOADS: kv };
  await recordDownload(e, GOOD, paid, "v1.15.0", new Date("2026-12-01T10:00:00Z"));
  const rec = await recordDownload(e, GOOD, paid, "v1.16.0", new Date("2026-12-05T10:00:00Z"));
  assert.equal(rec.firstDownload, "2026-12-01T10:00:00.000Z");
  assert.equal(rec.lastDownload, "2026-12-05T10:00:00.000Z");
  assert.equal(rec.count, 2);
  assert.deepEqual(rec.versions, ["v1.15.0", "v1.16.0"]);
  assert.deepEqual(JSON.parse(kv.m.get("email:buyer@example.com")), [GOOD]);
});

test("a broken record store doesn't stop the download", async () => {
  stub({ session: paid });
  const kv = { get: async () => { throw new Error("kv down"); }, put: async () => {} };
  const res = await worker.fetch(new Request(`https://dl.example/file?session_id=${GOOD}`), { ...env, DOWNLOADS: kv });
  assert.equal(res.status, 302);
});

test("the download page explains refunds after download", async () => {
  stub({ session: paid });
  const html = await (await get(`/download?session_id=${GOOD}`)).text();
  assert.match(html, /refunds are for problems we can't fix/);
  assert.match(html, /https:\/\/example\.com\/refunds\.html/);
});

test("download page links the install guide and names the _forever_ folder", async () => {
  stub({ session: paid });
  const html = await (await get(`/download?session_id=${GOOD}`)).text();
  assert.match(html, /href="https:\/\/example\.com\/install\.html"/);
  assert.match(html, /_forever_/);
});

// ---------------------------------------------------------------------------
// /resend
// ---------------------------------------------------------------------------
function memKV() {
  const m = new Map();
  return { get: async (k) => (m.has(k) ? m.get(k) : null), put: async (k, v) => { m.set(k, v); }, m };
}
function stubResend({ sessions = [], stripeStatus = 200 } = {}) {
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    calls.push({ url: String(url), init });
    if (String(url).startsWith("https://api.stripe.com/v1/checkout/sessions?")) {
      return new Response(JSON.stringify({ data: sessions }), { status: stripeStatus });
    }
    if (String(url) === "https://api.resend.com/emails") return new Response("{}", { status: 200 });
    return new Response("unexpected", { status: 500 });
  };
  return calls;
}
const renv = { ...env, RESEND_API_KEY: "re_x", MAIL_FROM: "AetherGuide <downloads@example.com>" };
const post = (fields, e = renv, ip = "1.2.3.4") => worker.fetch(new Request("https://dl.example/resend", {
  method: "POST", body: new URLSearchParams(fields), headers: { "CF-Connecting-IP": ip },
}), e);

test("resend form shows on GET", async () => {
  const res = await worker.fetch(new Request("https://dl.example/resend"), renv);
  assert.equal(res.status, 200);
  assert.match(await res.text(), /Email my download link/);
});

test("resend emails the link for a paid purchase", async () => {
  const calls = stubResend({ sessions: [
    { id: GOOD, status: "complete", payment_status: "paid", payment_link: "plink_123", customer_details: { email: "buyer@example.com" } },
    { id: "cs_test_otherproduct000", status: "complete", payment_status: "paid", payment_link: "plink_999" },
  ] });
  const res = await post({ email: "buyer@example.com" }, { ...renv, DOWNLOADS: memKV() });
  assert.equal(res.status, 200);
  assert.match(await res.text(), /Check your inbox/);
  const stripe = calls.find((c) => c.url.startsWith("https://api.stripe.com/"));
  assert.match(stripe.url, /customer_details%5Bemail%5D=buyer%40example\.com/);
  assert.doesNotMatch(stripe.url, /payment_link=/);
  const mail = calls.find((c) => c.url === "https://api.resend.com/emails");
  const body = JSON.parse(mail.init.body);
  assert.deepEqual(body.to, ["buyer@example.com"]);
  assert.match(body.text, new RegExp(`https://dl.example/download\\?session_id=${GOOD}`));
  assert.doesNotMatch(body.text, /otherproduct/);
});

test("resend gives the same answer and sends nothing when there's no purchase", async () => {
  const calls = stubResend({ sessions: [] });
  const res = await post({ email: "nobody@example.com" }, { ...renv, DOWNLOADS: memKV() });
  assert.match(await res.text(), /Check your inbox/);
  assert.equal(calls.filter((c) => c.url === "https://api.resend.com/emails").length, 0);
});

test("resend ignores unpaid sessions and bots", async () => {
  let calls = stubResend({ sessions: [{ id: GOOD, payment_status: "unpaid" }] });
  await post({ email: "buyer@example.com" }, { ...renv, DOWNLOADS: memKV() });
  assert.equal(calls.filter((c) => c.url === "https://api.resend.com/emails").length, 0);
  calls = stubResend({ sessions: [{ id: GOOD, status: "complete", payment_status: "paid", payment_link: "plink_123" }] });
  await post({ email: "buyer@example.com", website: "spam" }, { ...renv, DOWNLOADS: memKV() });
  assert.equal(calls.length, 0);
});

test("resend is rate limited per address", async () => {
  stubResend({ sessions: [] });
  const e = { ...renv, DOWNLOADS: memKV() };
  for (let i = 0; i < 3; i++) assert.equal((await post({ email: "a@example.com" }, e, `9.9.9.${i}`)).status, 200);
  assert.equal((await post({ email: "a@example.com" }, e, "9.9.9.9")).status, 429);
});

test("resend rejects a bad address and explains when email isn't set up", async () => {
  stubResend();
  assert.match(await (await post({ email: "not-an-email" })).text(), /doesn't look like an email/);
  const res = await post({ email: "a@example.com" }, env);
  assert.equal(res.status, 503);
});

test("other POSTs are still refused", async () => {
  const res = await worker.fetch(new Request("https://dl.example/download", { method: "POST" }), env);
  assert.equal(res.status, 405);
});

// ---------------------------------------------------------------------------
// /stripe-webhook
// ---------------------------------------------------------------------------
const WHSEC = "whsec_test_secret";
function signed(obj, secret = WHSEC, t = Math.floor(Date.now() / 1000)) {
  const body = JSON.stringify(obj);
  const sig = createHmac("sha256", secret).update(`${t}.${body}`).digest("hex");
  return { body, header: `t=${t},v1=${sig}` };
}
const wenv = () => ({ ...renv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: memKV() });
const hook = (obj, e, header) => {
  const s = signed(obj);
  return worker.fetch(new Request("https://dl.example/stripe-webhook", {
    method: "POST", body: s.body, headers: { "Stripe-Signature": header || s.header },
  }), e);
};
const completed = (over = {}) => ({ type: "checkout.session.completed", data: { object: {
  id: GOOD, payment_status: "paid", payment_link: "plink_123", customer_details: { email: "buyer@example.com" }, ...over } } });

test("webhook signature check", async () => {
  const s = signed({ a: 1 });
  assert.equal(await verifyStripeSignature(s.body, s.header, WHSEC), true);
  assert.equal(await verifyStripeSignature(s.body + " ", s.header, WHSEC), false);
  assert.equal(await verifyStripeSignature(s.body, s.header, "whsec_other"), false);
  const old = signed({ a: 1 }, WHSEC, Math.floor(Date.now() / 1000) - 3600);
  assert.equal(await verifyStripeSignature(old.body, old.header, WHSEC), false);
});

test("paid purchase emails the download link once", async () => {
  const calls = stubResend();
  const e = wenv();
  assert.equal((await hook(completed(), e)).status, 200);
  assert.equal((await hook(completed(), e)).status, 200);   // Stripe retried
  const mails = calls.filter((c) => c.url === "https://api.resend.com/emails");
  assert.equal(mails.length, 1);
  const body = JSON.parse(mails[0].init.body);
  assert.deepEqual(body.to, ["buyer@example.com"]);
  assert.equal(body.subject, "Your AetherGuide Campaign download");
  assert.match(body.text, new RegExp(`https://dl.example/download\\?session_id=${GOOD}`));
});

test("webhook ignores other products, unpaid sessions and bad signatures", async () => {
  const calls = stubResend();
  assert.equal((await hook(completed({ payment_link: "plink_999" }), wenv())).status, 200);
  assert.equal((await hook(completed({ payment_status: "unpaid" }), wenv())).status, 200);
  assert.equal((await hook({ type: "charge.refunded", data: { object: {} } }, wenv())).status, 200);
  assert.equal((await hook(completed(), wenv(), "t=1,v1=bad")).status, 400);
  assert.equal(calls.filter((c) => c.url === "https://api.resend.com/emails").length, 0);
  const res = await worker.fetch(new Request("https://dl.example/stripe-webhook", { method: "POST", body: "{}" }), renv);
  assert.equal(res.status, 503);
});

test("a failed email asks Stripe to retry", async () => {
  globalThis.fetch = async () => new Response("down", { status: 500 });
  assert.equal((await hook(completed(), wenv())).status, 500);
});

// "Vote on what's next" tests live in their own file.
import "./votes.test.mjs";
