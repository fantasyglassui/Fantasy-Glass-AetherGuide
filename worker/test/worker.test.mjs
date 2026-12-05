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

// ---------------------------------------------------------------------------
// Several products: guide packs and the Complete bundle (products.js)
// ---------------------------------------------------------------------------
const C1 = "cs_test_campaign000001";
const P1 = "cs_test_profession0001";
const B1 = "cs_test_bundle00000001";
const O1 = "cs_test_ownerbundle001";
const penv = {
  ...renv,
  PAYMENT_LINK_PROFESSIONS: "plink_prof",
  PAYMENT_LINK_ENDGAME: "TODO: Payment Link for the Endgame pack",
  PAYMENT_LINK_BUNDLE: "plink_bundle",
  PAYMENT_LINK_BUNDLE_OWNER: "plink_owner",
  BUNDLE_OWNER_URL: "https://buy.stripe.com/owner",
  BUNDLE_OWNER_PRICE: "$18",
};
const sess = (id, link, over = {}) => ({ id, status: "complete", payment_status: "paid", payment_link: link,
  customer_details: { email: "buyer@example.com" }, ...over });

// Stripe (one session by id, or the email search), GitHub (the latest release has only the
// campaign; an older pack release has the professions zip) and Resend.
function stubAll({ sessions = [], latest, releases } = {}) {
  const calls = [];
  latest = latest || { tag_name: "v1.16.2", assets: [{ name: "AetherGuide_Campaign-v1.16.2.zip", url: "https://api.github.com/assets/c" }] };
  releases = releases || [
    latest,
    { tag_name: "draft", draft: true, assets: [{ name: "AetherGuide_Professions-v9.0.0.zip", url: "https://api.github.com/assets/draft" }] },
    { tag_name: "professions-v1.1.0", assets: [{ name: "AetherGuide_Professions-v1.1.0.zip", url: "https://api.github.com/assets/p" }] },
  ];
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    calls.push({ url: u, init });
    if (u.startsWith("https://api.stripe.com/v1/checkout/sessions?")) return Response.json({ data: sessions });
    if (u === "https://api.stripe.com/v1/checkout/sessions" && init.method === "POST") {
      return Response.json({ id: "cs_test_createdowner01", url: "https://checkout.stripe.com/c/pay/cs_test_createdowner01" });
    }
    const one = /^https:\/\/api\.stripe\.com\/v1\/checkout\/sessions\/([^?]+)/.exec(u);
    if (one) {
      const s = sessions.find((x) => x.id === decodeURIComponent(one[1]));
      return s ? Response.json(s) : new Response("{}", { status: 404 });
    }
    if (u.endsWith("/releases/latest")) return Response.json(latest);
    if (u.includes("/releases?per_page=100")) return Response.json(releases);
    if (u.startsWith("https://api.github.com/assets/")) {
      return new Response(null, { status: 302, headers: { Location: `https://objects.example/${u.split("/").pop()}.zip` } });
    }
    if (u === "https://api.resend.com/emails") return new Response("{}", { status: 200 });
    return new Response("unexpected", { status: 500 });
  };
  return calls;
}
const pget = (path, e = penv) => worker.fetch(new Request("https://dl.example" + path), e);
const mails = (calls) => calls.filter((c) => c.url === "https://api.resend.com/emails").map((c) => JSON.parse(c.init.body));

test("with only the campaign on sale, the download page doesn't search other purchases", async () => {
  const calls = stubAll({ sessions: [sess(C1, "plink_123")] });
  const res = await pget(`/download?session_id=${C1}`, env);
  assert.equal(res.status, 200);
  assert.equal(calls.filter((c) => c.url.includes("checkout/sessions?")).length, 0);
  assert.equal(calls.filter((c) => c.url.includes("/releases?")).length, 0);
  const html = await res.text();
  assert.match(html, /Thanks for buying the AetherGuide Campaign/);
  assert.match(html, /Download the campaign/);
  assert.match(html, /put all 6 <code>AetherGuide_Campaign<\/code> folders in/);
});

test("a pack purchase shows the pack from an older release, with the version from its zip", async () => {
  const calls = stubAll({ sessions: [sess(P1, "plink_prof")] });
  const html = await (await pget(`/download?session_id=${P1}`)).text();
  assert.match(html, /Thanks for buying the Professions pack/);
  assert.match(html, /v1\.1\.0/);
  assert.doesNotMatch(html, /v9\.0\.0/);   // drafts are skipped
  assert.match(html, new RegExp(`/file\\?session_id=${P1}&amp;pack=professions`));
  assert.match(html, /AetherGuide_Professions/);
  assert.ok(calls.some((c) => c.url.includes("/releases?per_page=100")));
});

test("one page shows every pack the buyer owns, each linked through the purchase that includes it", async () => {
  stubAll({ sessions: [sess(C1, "plink_123"), sess(P1, "plink_prof"), sess("cs_test_otherstore0001", "plink_999")] });
  const html = await (await pget(`/download?session_id=${C1}`)).text();
  assert.match(html, /Your AetherGuide downloads/);
  assert.match(html, new RegExp(`/file\\?session_id=${C1}&amp;pack=campaign`));
  assert.match(html, new RegExp(`/file\\?session_id=${P1}&amp;pack=professions`));
  assert.doesNotMatch(html, /otherstore/);
  assert.doesNotMatch(html, /Endgame pack/);
});

test("a refunded other purchase isn't shown", async () => {
  stubAll({ sessions: [sess(C1, "plink_123"), sess(P1, "plink_prof", { payment_intent: { latest_charge: { refunded: true } } })] });
  const html = await (await pget(`/download?session_id=${C1}`)).text();
  assert.doesNotMatch(html, /pack=professions/);
});

test("the bundle owns everything; packs without a release say not out yet", async () => {
  stubAll({ sessions: [sess(B1, "plink_bundle")] });
  const html = await (await pget(`/download?session_id=${B1}`)).text();
  for (const name of ["AetherGuide Campaign", "Professions pack", "Endgame pack", "Dungeons and classes pack", "Forever extras pack"]) {
    assert.match(html, new RegExp(name));
  }
  assert.equal((html.match(/Not out yet/g) || []).length, 9);   // 3 packs without a release in this test, plus the six 3.0 packs
  assert.doesNotMatch(html, /campaign owner price/);   // already owns every pack
});

test("campaign owners are offered the bundle at the owner price; others aren't", async () => {
  stubAll({ sessions: [sess(C1, "plink_123")] });
  let html = await (await pget(`/download?session_id=${C1}`)).text();
  assert.match(html, /campaign owner price/);
  assert.match(html, /\$18/);
  assert.match(html, /href="https:\/\/buy\.stripe\.com\/owner\?client_reference_id=/);
  stubAll({ sessions: [sess(P1, "plink_prof")] });
  html = await (await pget(`/download?session_id=${P1}`)).text();
  assert.doesNotMatch(html, /campaign owner price/);
  stubAll({ sessions: [sess(C1, "plink_123")] });
  html = await (await pget(`/download?session_id=${C1}`, { ...penv, BUNDLE_OWNER_URL: "TODO: https://buy.stripe.com/..." })).text();
  assert.doesNotMatch(html, /campaign owner price/);
});

// The owner price without a public link: the service checks the campaign purchase
// and creates the checkout itself (BUNDLE_OWNER_PRICE_ID).
const oenv = { ...penv, BUNDLE_OWNER_PRICE_ID: "price_owner18", BUNDLE_OWNER_URL: "" };
const opost = (sessionId, e = oenv) => worker.fetch(new Request("https://dl.example/bundle-owner", {
  method: "POST", body: new URLSearchParams(sessionId === undefined ? {} : { session_id: sessionId }) }), e);
const created = (over = {}) => ({ id: "cs_test_createdowner01", status: "complete", payment_status: "paid", payment_link: null,
  client_reference_id: C1, metadata: { aetherguide_product: "bundle-owner", campaign_session: C1 },
  customer_details: { email: "buyer@example.com" }, ...over });

test("with the owner price set up, campaign owners get a button that asks the service, not a public link", async () => {
  stubAll({ sessions: [sess(C1, "plink_123")] });
  const html = await (await pget(`/download?session_id=${C1}`, oenv)).text();
  assert.match(html, /campaign owner price/);
  assert.match(html, /<form method="post" action="\/bundle-owner"><input type="hidden" name="session_id" value="cs_test_campaign000001">/);
  assert.doesNotMatch(html, /buy\.stripe\.com/);
});

test("the service creates the owner-price checkout only for a campaign purchase", async () => {
  const calls = stubAll({ sessions: [sess(C1, "plink_123")] });
  const res = await opost(C1);
  assert.equal(res.status, 303);
  assert.equal(res.headers.get("Location"), "https://checkout.stripe.com/c/pay/cs_test_createdowner01");
  const call = calls.find((c) => c.url === "https://api.stripe.com/v1/checkout/sessions" && c.init.method === "POST");
  const body = new URLSearchParams(String(call.init.body));
  assert.equal(body.get("line_items[0][price]"), "price_owner18");
  assert.equal(body.get("managed_payments[enabled]"), "true");
  assert.equal(body.get("mode"), "payment");
  assert.equal(body.get("client_reference_id"), C1);
  assert.equal(body.get("metadata[aetherguide_product]"), "bundle-owner");
  assert.equal(body.get("customer_email"), "buyer@example.com");
  assert.equal(body.get("success_url"), "https://dl.example/download?session_id={CHECKOUT_SESSION_ID}");
  assert.equal(call.init.headers["Stripe-Version"], "2025-03-31.basil");
});

test("no owner-price checkout without the campaign, a valid purchase, or the setting", async () => {
  let calls = stubAll({ sessions: [sess(P1, "plink_prof")] });
  assert.equal((await opost(P1)).status, 403);
  assert.equal((await opost("not-a-session")).status, 400);
  assert.equal((await opost(undefined)).status, 400);
  assert.equal((await opost(C1, penv)).status, 404);   // no BUNDLE_OWNER_PRICE_ID
  assert.equal(calls.filter((c) => c.init.method === "POST" && c.url.includes("checkout/sessions")).length, 0);
  calls = stubAll({ sessions: [sess(B1, "plink_bundle")] });
  assert.equal((await opost(B1)).status, 409);           // the full bundle: already owns every pack
  calls = stubAll({ sessions: [sess(C1, "plink_123"), sess(B1, "plink_bundle")] });
  assert.equal((await opost(C1)).status, 409);
  assert.equal((await worker.fetch(new Request("https://dl.example/bundle-owner"), oenv)).status, 302);
});

test("a checkout the service created counts as the owner-price bundle, still only for campaign owners", async () => {
  stubAll({ sessions: [created(), sess(C1, "plink_123")] });
  assert.equal((await pget("/file?session_id=cs_test_createdowner01&pack=professions", oenv)).status, 302);
  assert.equal((await pget("/file?session_id=cs_test_createdowner01&pack=campaign", oenv)).status, 403);
  let html = await (await pget("/download?session_id=cs_test_createdowner01", oenv)).text();
  assert.match(html, /pack=professions/);
  // A different email works through client_reference_id ...
  stubAll({ sessions: [created({ customer_details: { email: "other@example.com" } }), sess(C1, "plink_123")] });
  assert.equal((await pget("/file?session_id=cs_test_createdowner01&pack=professions", oenv)).status, 302);
  // ... but not when that purchase isn't the campaign.
  stubAll({ sessions: [created({ client_reference_id: P1, customer_details: { email: "other@example.com" } }), sess(P1, "plink_prof")] });
  assert.equal((await pget("/file?session_id=cs_test_createdowner01&pack=professions", oenv)).status, 403);
  // Metadata on a Payment Link purchase doesn't change what it is.
  stubAll({ sessions: [sess(P1, "plink_prof", { metadata: { aetherguide_product: "bundle" } })] });
  assert.equal((await pget(`/file?session_id=${P1}&pack=endgame`, oenv)).status, 403);
  // Someone else's checkout with no product isn't ours.
  stubAll({ sessions: [created({ metadata: {} })] });
  assert.equal((await pget("/download?session_id=cs_test_createdowner01", oenv)).status, 403);
});

test("the owner-price bundle gives every pack but not the campaign", async () => {
  stubAll({ sessions: [sess(O1, "plink_owner"), sess(C1, "plink_123")] });
  assert.equal((await pget(`/file?session_id=${O1}&pack=professions`)).status, 302);
  assert.equal((await pget(`/file?session_id=${O1}&pack=campaign`)).status, 403);
});

test("the owner-price bundle gives nothing to someone who doesn't own the campaign", async () => {
  stubAll({ sessions: [sess(O1, "plink_owner")] });
  assert.equal((await pget(`/file?session_id=${O1}&pack=professions`)).status, 403);
  const html = await (await pget(`/download?session_id=${O1}`)).text();
  assert.match(html, /couldn't find a campaign purchase/);
  assert.doesNotMatch(html, /pack=professions/);
});

test("the owner-price bundle works when the campaign was bought with another email", async () => {
  const other = sess(C1, "plink_123", { customer_details: { email: "old@example.com" } });
  const bundle = sess(O1, "plink_owner", { client_reference_id: C1 });
  // The email search only finds the bundle; the campaign is found through client_reference_id.
  const calls = stubAll({ sessions: [bundle, other] });
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => (String(url).startsWith("https://api.stripe.com/v1/checkout/sessions?")
    ? Response.json({ data: [bundle] }) : realFetch(url, init));
  assert.equal((await pget(`/file?session_id=${O1}&pack=professions`)).status, 302);
  const html = await (await pget(`/download?session_id=${O1}`)).text();
  assert.doesNotMatch(html, /couldn't find a campaign purchase/);
  assert.match(html, /pack=professions/);
  void calls;
});

test("the owner-price offer link carries the campaign purchase and the email", async () => {
  stubAll({ sessions: [sess(C1, "plink_123")] });
  const html = await (await pget(`/download?session_id=${C1}`)).text();
  assert.match(html, new RegExp(`href="https://buy\\.stripe\\.com/owner\\?client_reference_id=${C1}&amp;prefilled_email=buyer%40example\\.com"`));
});

test("file downloads a pack the purchase includes, and refuses one it doesn't", async () => {
  stubAll({ sessions: [sess(P1, "plink_prof"), sess(B1, "plink_bundle"), sess(C1, "plink_123")] });
  let res = await pget(`/file?session_id=${P1}&pack=professions`);
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("Location"), "https://objects.example/p.zip");
  assert.equal((await pget(`/file?session_id=${P1}`)).headers.get("Location"), "https://objects.example/p.zip");
  assert.equal((await pget(`/file?session_id=${P1}&pack=campaign`)).status, 403);
  assert.equal((await pget(`/file?session_id=${C1}&pack=professions`)).status, 403);
  assert.equal((await pget(`/file?session_id=${P1}&pack=nonsense`)).status, 403);
  res = await pget(`/file?session_id=${B1}&pack=endgame`);
  assert.equal(res.status, 404);
  assert.match(await res.text(), /isn't out yet/);
  // Old campaign links (no pack) still give the campaign.
  assert.equal((await pget(`/file?session_id=${C1}`)).headers.get("Location"), "https://objects.example/c.zip");
});

test("a pack download is recorded with the pack's name", async () => {
  stubAll({ sessions: [sess(P1, "plink_prof")] });
  const kv = memKV();
  await pget(`/file?session_id=${P1}&pack=professions`, { ...penv, DOWNLOADS: kv });
  assert.deepEqual(JSON.parse(kv.m.get(`session:${P1}`)).versions, ["professions v1.1.0"]);
});

test("TODO placeholders are never treated as Payment Links", async () => {
  stubAll({ sessions: [sess(P1, "TODO: Payment Link for the Endgame pack")] });
  assert.equal((await pget(`/download?session_id=${P1}`)).status, 403);
});

test("resend sends a link for every purchase, named by product", async () => {
  const calls = stubAll({ sessions: [sess(C1, "plink_123"), sess(P1, "plink_prof"), sess("cs_test_otherstore0001", "plink_999")] });
  const res = await post({ email: "buyer@example.com" }, { ...penv, DOWNLOADS: memKV() });
  assert.match(await res.text(), /one for each purchase/);
  const [m] = mails(calls);
  assert.equal(m.subject, "Your AetherGuide download links");
  assert.match(m.text, new RegExp(`AetherGuide Campaign: https://dl.example/download\\?session_id=${C1}`));
  assert.match(m.text, new RegExp(`Professions pack: https://dl.example/download\\?session_id=${P1}`));
  assert.doesNotMatch(m.text, /otherstore/);
  const search = calls.find((c) => c.url.includes("checkout/sessions?"));
  assert.match(search.url, /expand%5B%5D=data\.payment_intent\.latest_charge/);
});

test("resend form says it covers packs and the bundle", async () => {
  const html = await (await worker.fetch(new Request("https://dl.example/resend"), penv)).text();
  assert.match(html, /a guide pack or the Complete bundle/);
});

test("webhook emails pack and bundle buyers with the product's name", async () => {
  const calls = stubAll();
  const e = { ...wenv(), ...penv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: memKV() };
  assert.equal((await hook(completed({ id: P1, payment_link: "plink_prof" }), e)).status, 200);
  assert.equal((await hook(completed({ id: B1, payment_link: "plink_bundle" }), e)).status, 200);
  const [a, b] = mails(calls);
  assert.equal(a.subject, "Your Professions pack download");
  assert.match(a.text, /Thanks for buying the Professions pack!/);
  assert.equal(b.subject, "Your AetherGuide Complete bundle download");
});

// ---------------------------------------------------------------------------
// Gifts and guild packs
// ---------------------------------------------------------------------------
const G1 = "cs_test_giftbundle0001";
const W5 = "cs_test_guildfive00001";
const genv = { ...penv, PAYMENT_LINK_BUNDLE: "plink_bundle,plink_giftbundle", PAYMENT_LINK_GUILD5: "plink_guild5" };
const giftField = (v) => ({ custom_fields: [{ key: "giftemail", type: "text", text: { value: v } }] });

test("a gift emails the friend their link and tells the buyer it went", async () => {
  const calls = stubAll();
  const kv = memKV();
  const e = { ...wenv(), ...genv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: kv };
  assert.equal((await hook(completed({ id: G1, payment_link: "plink_giftbundle", ...giftField(" Friend@Example.com ") }), e)).status, 200);
  const [toFriend, toBuyer] = mails(calls);
  assert.deepEqual(toFriend.to, ["friend@example.com"]);
  assert.equal(toFriend.subject, "A gift for you: AetherGuide Complete bundle");
  assert.match(toFriend.text, new RegExp(`session_id=${G1}`));
  assert.deepEqual(toBuyer.to, ["buyer@example.com"]);
  assert.match(toBuyer.text, /on its way to friend@example\.com/);
  assert.doesNotMatch(toBuyer.text, /session_id=/);   // the link is the friend's
});

test("a gift link made in the dashboard: the friend's email under its derived key", async () => {
  const calls = stubAll();
  const kv = memKV();
  const e = { ...wenv(), ...genv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: kv };
  const field = { custom_fields: [{ key: "yourfriendsemailgetsthedownloadlink", type: "text", text: { value: "pal@example.com" } }] };
  assert.equal((await hook(completed({ id: G1, payment_link: "plink_giftbundle", ...field }), e)).status, 200);
  const [toFriend] = mails(calls);
  assert.deepEqual(toFriend.to, ["pal@example.com"]);
});

test("a gift belongs to the friend: on their resend, not the buyer's", async () => {
  const gift = sess(G1, "plink_giftbundle", giftField("friend@example.com"));
  const own = sess(C1, "plink_123");
  const kv = memKV();
  await kv.put("gifts:friend@example.com", JSON.stringify([G1]));
  let calls = stubAll({ sessions: [own, gift] });
  await post({ email: "buyer@example.com" }, { ...genv, DOWNLOADS: kv });
  let [m] = mails(calls);
  assert.match(m.text, new RegExp(C1));
  assert.doesNotMatch(m.text, new RegExp(G1));
  calls = stubAll({ sessions: [gift] });
  globalThis.fetch = ((inner) => async (u, init) => (String(u).includes("checkout/sessions?") ? Response.json({ data: [] }) : inner(u, init)))(globalThis.fetch);
  await post({ email: "friend@example.com" }, { ...genv, DOWNLOADS: kv });
  [m] = mails(calls);
  assert.deepEqual(m.to, ["friend@example.com"]);
  assert.match(m.text, new RegExp(G1));
});

test("a gift's download page is the friend's and doesn't show the buyer's purchases", async () => {
  stubAll({ sessions: [sess(G1, "plink_giftbundle", giftField("friend@example.com")), sess(P1, "plink_prof")] });
  const html = await (await pget(`/download?session_id=${G1}`, genv)).text();
  assert.match(html, /Purchased with friend@example\.com/);
  assert.doesNotMatch(html, /buyer@example\.com/);
});

test("a guild pack emails one seat link per player", async () => {
  const calls = stubAll();
  const e = { ...wenv(), ...genv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: memKV() };
  assert.equal((await hook(completed({ id: W5, payment_link: "plink_guild5" }), e)).status, 200);
  const [m] = mails(calls);
  assert.equal(m.subject, "Your AetherGuide Guild pack (5 players) seat links");
  for (let i = 1; i <= 5; i++) assert.match(m.text, new RegExp(`Seat ${i}: https://dl.example/download\\?session_id=${W5}&seat=${i}`));
  assert.doesNotMatch(m.text, /seat=6/);
});

test("emailed links use DOWNLOAD_URL even when Stripe calls the workers.dev address", async () => {
  const calls = stubAll();
  const e = { ...wenv(), ...genv, STRIPE_WEBHOOK_SECRET: WHSEC, DOWNLOADS: memKV(), DOWNLOAD_URL: "https://download.example" };
  assert.equal((await hook(completed({ id: W5, payment_link: "plink_guild5" }), e)).status, 200);
  const [m] = mails(calls);
  assert.match(m.text, new RegExp(`Seat 1: https://download.example/download\\?session_id=${W5}&seat=1`));
  assert.doesNotMatch(m.text, /dl\.example/);
});

test("a guild seat page shows the bundle only; the buyer's page lists the seats", async () => {
  stubAll({ sessions: [sess(W5, "plink_guild5"), sess(P1, "plink_prof")] });
  let html = await (await pget(`/download?session_id=${W5}&seat=3`, genv)).text();
  assert.match(html, /guild seat 3 of 5/);
  assert.match(html, /AetherGuide Campaign/);
  assert.doesNotMatch(html, /buyer@example\.com/);
  assert.doesNotMatch(html, /Seat links for your guild/);
  assert.match(html, /pack=campaign&amp;seat=3|pack=campaign&seat=3/);
  html = await (await pget(`/download?session_id=${W5}`, genv)).text();
  assert.match(html, /Seat links for your guild/);
  assert.match(html, new RegExp(`session_id=${W5}&amp;seat=5`));
  html = await (await pget(`/download?session_id=${W5}&seat=9`, genv)).text();
  assert.match(html, /Seat links for your guild/);   // no seat 9: the buyer's page
});

// ---------------------------------------------------------------------------
// Update emails
// ---------------------------------------------------------------------------
function fullKV() {
  const m = new Map();
  return {
    m,
    get: async (k) => (m.has(k) ? m.get(k) : null),
    put: async (k, v) => { m.set(k, v); },
    delete: async (k) => { m.delete(k); },
    // Two keys per page, to exercise the cursor.
    list: async ({ prefix = "", cursor } = {}) => {
      const keys = [...m.keys()].filter((k) => k.startsWith(prefix)).sort();
      const start = cursor ? parseInt(cursor, 10) : 0;
      const page = keys.slice(start, start + 2).map((name) => ({ name }));
      const done = start + 2 >= keys.length;
      return { keys: page, list_complete: done, cursor: done ? undefined : String(start + 2) };
    },
  };
}
const saveNews = (sessionId, on, e) => worker.fetch(new Request("https://dl.example/updates", {
  method: "POST", body: new URLSearchParams(on ? { session_id: sessionId, news: "on" } : { session_id: sessionId }),
}), e);

test("the download page has the update-email box, and saving it turns emails on and off", async () => {
  stubAll({ sessions: [sess(C1, "plink_123"), sess(P1, "plink_prof")] });
  const e = { ...penv, DOWNLOADS: fullKV() };
  let html = await (await pget(`/download?session_id=${C1}`, e)).text();
  assert.match(html, /name="news" value="on">/);   // not ticked yet
  let res = await saveNews(C1, true, e);
  assert.equal(res.status, 303);
  assert.equal(res.headers.get("Location"), `/download?session_id=${C1}&news=on`);
  const rec = JSON.parse(e.DOWNLOADS.m.get("news:buyer@example.com"));
  assert.deepEqual(rec.products.sort(), ["campaign", "professions"]);
  assert.equal(rec.link, C1);
  assert.match(rec.token, /^[0-9a-f-]{36}$/);
  html = await (await pget(`/download?session_id=${C1}&news=on`, e)).text();
  assert.match(html, /value="on" checked>/);
  assert.match(html, /We'll email you when something you own gets a new version/);
  res = await saveNews(C1, false, e);
  assert.equal(res.headers.get("Location"), `/download?session_id=${C1}&news=off`);
  assert.equal(e.DOWNLOADS.m.has("news:buyer@example.com"), false);
});

test("update emails can't be turned on without a paid purchase", async () => {
  stubAll({ sessions: [sess(C1, "plink_123", { payment_status: "unpaid" })] });
  const e = { ...penv, DOWNLOADS: fullKV() };
  assert.equal((await saveNews(C1, true, e)).status, 402);
  assert.equal((await saveNews("cs_live_<x>", true, e)).status, 400);
  assert.equal(e.DOWNLOADS.m.size, 0);
});

test("one-click unsubscribe needs the right token, by link or by a mail app's POST", async () => {
  const e = { ...penv, DOWNLOADS: fullKV() };
  const put = () => e.DOWNLOADS.m.set("news:buyer@example.com", JSON.stringify({ email: "buyer@example.com", token: "tok-123", products: ["campaign"], link: C1, sent: [] }));
  put();
  let res = await pget("/unsubscribe?e=buyer%40example.com&t=wrong", e);
  assert.equal(res.status, 200);
  assert.ok(e.DOWNLOADS.m.has("news:buyer@example.com"));
  res = await pget("/unsubscribe?e=buyer%40example.com&t=tok-123", e);
  assert.match(await res.text(), /You won't get any more update emails/);
  assert.equal(e.DOWNLOADS.m.has("news:buyer@example.com"), false);
  put();
  res = await worker.fetch(new Request("https://dl.example/unsubscribe?e=Buyer%40example.com&t=tok-123", {
    method: "POST", body: "List-Unsubscribe=One-Click", headers: { "Content-Type": "application/x-www-form-urlencoded" },
  }), e);
  assert.equal(res.status, 200);
  assert.equal(e.DOWNLOADS.m.has("news:buyer@example.com"), false);
});

const ADMIN = "admin-secret-token";
const news = (body, e, token = ADMIN) => worker.fetch(new Request("https://dl.example/admin/news", {
  method: "POST", body: JSON.stringify(body), headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
}), e);
function newsEnv() {
  const kv = fullKV();
  const add = (email, products, sent = []) => kv.m.set(`news:${email}`, JSON.stringify({ email, token: `t-${email}`, products, link: C1, sent }));
  add("campaign@example.com", ["campaign"]);
  add("pack@example.com", ["professions"]);
  add("bundle@example.com", ["bundle"]);
  add("owner@example.com", ["campaign", "bundle-owner"]);
  add("done@example.com", ["professions"], ["professions@v1.2.0"]);
  kv.m.set("session:cs_test_x", "{}");   // not a sign-up
  return { ...penv, NEWS_ADMIN_TOKEN: ADMIN, DOWNLOADS: kv };
}
const update = { item: "professions", version: "v1.2.0", changes: ["* New: Leatherworking to 300.", "Fixed a wrong herb spot in Feralas."] };

test("the news endpoint is hidden without a token and refuses a wrong one", async () => {
  stubAll();
  assert.equal((await news(update, { ...newsEnv(), NEWS_ADMIN_TOKEN: undefined })).status, 404);
  assert.equal((await news(update, newsEnv(), "nope")).status, 401);
  const e = newsEnv();
  assert.equal((await worker.fetch(new Request("https://dl.example/admin/news", { headers: { Authorization: `Bearer ${ADMIN}` } }), e)).status, 405);
  assert.equal((await news({ ...update, item: "nonsense" }, e)).status, 400);
  assert.equal((await news({ ...update, version: "" }, e)).status, 400);
  assert.equal((await news({ ...update, changes: [] }, e)).status, 400);
});

test("a dry run counts the owners without sending", async () => {
  const calls = stubAll();
  const res = await news({ ...update, dryRun: true }, newsEnv());
  const out = await res.json();
  assert.equal(out.owners, 4);   // pack, bundle, owner bundle, and the one already sent
  assert.equal(out.alreadySent, 1);
  assert.equal(out.sent, 0);
  assert.equal(mails(calls).length, 0);
});

test("update news goes once to everyone who owns the item, with what changed and an unsubscribe link", async () => {
  const calls = stubAll();
  const e = newsEnv();
  const out = await (await news(update, e)).json();
  assert.equal(out.sent, 3);
  assert.equal(out.more, false);
  const sent = mails(calls);
  assert.deepEqual(sent.map((m) => m.to[0]).sort(), ["bundle@example.com", "owner@example.com", "pack@example.com"]);
  const m = sent.find((x) => x.to[0] === "pack@example.com");
  assert.equal(m.subject, "Professions pack v1.2.0 is out");
  assert.match(m.text, /\* New: Leatherworking to 300\./);
  assert.match(m.text, /\* Fixed a wrong herb spot in Feralas\./);
  assert.match(m.text, new RegExp(`https://dl.example/download\\?session_id=${C1}`));
  assert.equal(m.headers["List-Unsubscribe"], "<https://dl.example/unsubscribe?e=pack%40example.com&t=t-pack%40example.com>");
  assert.equal(m.headers["List-Unsubscribe-Post"], "List-Unsubscribe=One-Click");
  assert.match(m.html, /Stop these emails/);
  // Sending again sends nothing new.
  const again = await (await news(update, e)).json();
  assert.equal(again.sent, 0);
  assert.equal(again.alreadySent, 4);
});

test("news for the campaign doesn't go to pack-only or owner-bundle buyers", async () => {
  const calls = stubAll();
  await news({ ...update, item: "campaign", version: "v1.17.0" }, newsEnv());
  assert.deepEqual(mails(calls).map((m) => m.to[0]).sort(), ["bundle@example.com", "campaign@example.com", "owner@example.com"]);
});

test("news sends in batches and says when there are more", async () => {
  const calls = stubAll();
  const e = newsEnv();
  const first = await (await news({ ...update, max: 2 }, e)).json();
  assert.equal(first.sent, 2);
  assert.equal(first.more, true);
  const second = await (await news({ ...update, max: 2 }, e)).json();
  assert.equal(second.sent, 1);
  assert.equal(second.more, false);
  assert.equal(mails(calls).length, 3);
});

// "Vote on what's next" tests live in their own file.
import "./votes.test.mjs";
