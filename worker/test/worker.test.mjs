// Tests for the download Worker with Stripe and GitHub stubbed out.
// Run: node --test worker/test/worker.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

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
