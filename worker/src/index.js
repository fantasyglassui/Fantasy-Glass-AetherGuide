// AetherGuide campaign download service (Cloudflare Worker).
//
// Stripe redirects a buyer here after payment:
//   /download?session_id=cs_...   -> checks the session is paid, shows the download page
//   /file?session_id=cs_...       -> checks again, then sends the latest campaign zip
//
// The zip comes from the newest release of the private campaign repo, so a
// buyer's link always gives the current version.
//
// Settings (see worker/README.md):
//   STRIPE_SECRET_KEY  secret  restricted key with read access to Checkout Sessions
//   GITHUB_TOKEN       secret  fine-grained token, Contents: read, campaign repo only
//   GH_REPO            var     owner/name of the private campaign repo
//   PAYMENT_LINK_ID    var     optional: only accept sessions from this Payment Link (plink_...)
//   SITE_URL           var     the public website, for links back
//   SUPPORT_EMAIL      var     shown when something goes wrong
//   DOWNLOADS          KV      optional: records when each purchase first downloads,
//                              looked up by "session:cs_..." or "email:buyer@example.com";
//                              also holds the rate limits for /resend
//   RESEND_API_KEY     secret  optional: Resend API key, for emailing lost download links
//   MAIL_FROM          var     sender for those emails, e.g. "AetherGuide <downloads@fantasyglassui.com>"
//   STRIPE_WEBHOOK_SECRET secret optional: signing secret (whsec_...) of the Stripe webhook that
//                              sends checkout.session.completed to /stripe-webhook; with it, each
//                              buyer is emailed their download link as soon as they've paid
//
// /votes, /vote -> "Vote on what's next" for pack owners (see votes.js and polls.js);
//                VOTES KV (optional, falls back to DOWNLOADS) holds the votes
//
// /resend  -> a form where a buyer enters their email; if it bought the campaign,
//             the download link is emailed to that address (never shown on screen).

import { castVote, readTotals, votePreflight } from "./votes.js";

const SESSION_ID = /^cs_(test|live)_[A-Za-z0-9]{10,200}$/;
const ASSET_NAME = /^AetherGuide_Campaign.*\.zip$/i;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const isResendPost = request.method === "POST" && url.pathname === "/resend";
    if (request.method === "POST" && url.pathname === "/stripe-webhook") {
      return await stripeWebhook(request, url, env);
    }
    if (url.pathname === "/vote" || url.pathname === "/votes") {
      return await votes(request, url, env);
    }
    if (request.method !== "GET" && !isResendPost) {
      return new Response("Method not allowed", { status: 405 });
    }
    try {
      if (url.pathname === "/resend") {
        return isResendPost ? await resendLink(request, url, env) : resendForm(env);
      }
      if (url.pathname === "/download") return await downloadPage(url, env);
      if (url.pathname === "/file") return await downloadFile(url, env, ctx);
      if (url.pathname === "/") return Response.redirect(env.SITE_URL || "https://github.com", 302);
      return page(env, 404, "Page not found", "<p>This address doesn't lead anywhere. Use the download link from your purchase.</p>");
    } catch (err) {
      console.error(err);
      // Which service answered badly (e.g. "Stripe returned 403"), never any secret.
      const detail = /^(Stripe|GitHub|GitHub releases|GitHub asset|Resend) returned \d+$/.test(String(err && err.message))
        ? `<p class="fine">Details for support: ${escapeHtml(err.message)}</p>` : "";
      return page(env, 502, "Download unavailable",
        `<p>The download service couldn't reach Stripe, GitHub or the email service just now. Try again in a minute. If it keeps happening, email ${supportLink(env)}.</p>${detail}`);
    }
  },
};

async function votes(request, url, env) {
  if (request.method === "OPTIONS" && url.pathname === "/vote") return votePreflight(request, env);
  const cast = request.method === "POST" && url.pathname === "/vote";
  if (!cast && !(request.method === "GET" && url.pathname === "/votes")) {
    return new Response("Method not allowed", { status: 405 });
  }
  try {
    return cast ? await castVote(request, url, env, { verifySession, overLimit }) : await readTotals(request, url, env);
  } catch (err) {
    console.error(err);
    return new Response(JSON.stringify({ ok: false, error: "unavailable", message: "Voting couldn't reach Stripe just now. Try again in a minute." }), {
      status: 502,
      headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", "Access-Control-Allow-Origin": "*" },
    });
  }
}

// Returns the paid Checkout Session, or a Response explaining why not.
export async function verifySession(sessionId, env) {
  if (!sessionId || !SESSION_ID.test(sessionId)) {
    return page(env, 400, "That link isn't complete",
      "<p>The download link is missing its purchase code. Use the full link you were sent to after paying, or <a href=\"/resend\">get your link emailed to you</a>.</p>");
  }
  // Expand the payment's latest charge so refunded or disputed purchases can be refused.
  const query = "?expand[]=payment_intent.latest_charge";
  const res = await fetch(`https://api.stripe.com/v1/checkout/sessions/${encodeURIComponent(sessionId)}${query}`, {
    headers: { Authorization: `Bearer ${env.STRIPE_SECRET_KEY}` },
  });
  if (res.status === 404) {
    return page(env, 404, "Purchase not found",
      `<p>Stripe doesn't recognise this purchase code. If you paid, email ${supportLink(env)} with the email address you used.</p>`);
  }
  if (!res.ok) throw new Error(`Stripe returned ${res.status}`);

  const session = await res.json();
  const paid = session.payment_status === "paid" || session.payment_status === "no_payment_required";
  if (!paid) {
    return page(env, 402, "Payment not finished",
      "<p>This purchase hasn't been paid yet. If you just paid, wait a moment and reload this page.</p>");
  }
  const charge = session.payment_intent && session.payment_intent.latest_charge;
  if (charge && typeof charge === "object" && (charge.refunded || charge.disputed)) {
    return page(env, 410, "This purchase was refunded",
      `<p>This purchase has been refunded, so its download link no longer works. If you think that's a mistake, email ${supportLink(env)}.</p>`);
  }
  if (env.PAYMENT_LINK_ID && session.payment_link !== env.PAYMENT_LINK_ID) {
    return page(env, 403, "Not a campaign purchase",
      `<p>This purchase isn't for the AetherGuide Campaign. If that's a mistake, email ${supportLink(env)}.</p>`);
  }
  return session;
}

async function latestAsset(env) {
  const res = await fetch(`https://api.github.com/repos/${env.GH_REPO}/releases/latest`, {
    headers: githubHeaders(env, "application/vnd.github+json"),
  });
  if (!res.ok) throw new Error(`GitHub releases returned ${res.status}`);
  const release = await res.json();
  const asset = (release.assets || []).find((a) => ASSET_NAME.test(a.name));
  if (!asset) throw new Error("Latest release has no AetherGuide_Campaign zip");
  return { asset, version: release.tag_name };
}

async function downloadPage(url, env) {
  const sessionId = url.searchParams.get("session_id");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;

  const { version } = await latestAsset(env);
  const fileUrl = `/file?session_id=${encodeURIComponent(sessionId)}`;
  const email = session.customer_details && session.customer_details.email;
  return page(env, 200, "Thanks for buying the AetherGuide Campaign", `
    <p>Your download is ready${version ? `: version <strong>${escapeHtml(version)}</strong>` : ""}.</p>
    <p><a class="btn" href="${fileUrl}">Download the campaign</a></p>
    <p class="fine">Downloading gives you the campaign straight away. After you've downloaded it, refunds are for problems we can't fix, not changes of mind (${refundLink(env)}).</p>
    <p><strong>Bookmark this page.</strong> It's your download link, and it always gives you the newest version, so come back here for updates.</p>
    <p>Questions, tips and news: join <a href="https://discord.gg/qeSMwQWyPR">our Discord</a>.</p>${voteLink(env, sessionId)}
    <h2>Install</h2>
    <ol>
      <li>Install the free AetherGuide add-on first${freeLink(env)}.</li>
      <li>Unzip the download and put the <code>AetherGuide_Campaign</code> folder in <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>. Use the <code>_forever_</code> folder, not <code>_retail_</code> or a Classic one.</li>
      <li>Restart WoW. At character select, click AddOns and tick AetherGuide and the Complete Campaign.</li>
      <li>In game, type <code>/ag</code>, click the guide name and pick a route under Complete Campaign (12-60).</li>
    </ol>
    <p>${installLink(env)}</p>
    ${email ? `<p class="fine">Purchased with ${escapeHtml(email)}.</p>` : ""}`);
}

async function downloadFile(url, env, ctx) {
  const sessionId = url.searchParams.get("session_id");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;

  const { asset, version } = await latestAsset(env);
  // Keep a record for refund requests; never let it hold up or break the download.
  const record = recordDownload(env, sessionId, session, version).catch((err) => console.error(err));
  if (ctx && ctx.waitUntil) ctx.waitUntil(record);
  else await record;
  // GitHub answers an asset request with a redirect to a short-lived signed
  // URL. Send the buyer there directly, without our token.
  const res = await fetch(asset.url, {
    headers: githubHeaders(env, "application/octet-stream"),
    redirect: "manual",
  });
  const location = res.headers.get("Location");
  if (res.status >= 300 && res.status < 400 && location) {
    return new Response(null, { status: 302, headers: { Location: location, "Cache-Control": "no-store" } });
  }
  if (res.ok) {
    return new Response(res.body, {
      headers: {
        "Content-Type": "application/zip",
        "Content-Disposition": `attachment; filename="${asset.name.replace(/"/g, "")}"`,
        "Cache-Control": "no-store",
      },
    });
  }
  throw new Error(`GitHub asset returned ${res.status}`);
}

// Records each download in KV: "session:<id>" holds the first and latest download
// time, the count and versions; "email:<address>" lists that buyer's purchases.
export async function recordDownload(env, sessionId, session, version, now = new Date()) {
  if (!env.DOWNLOADS) return null;
  const key = `session:${sessionId}`;
  const time = now.toISOString();
  const email = ((session.customer_details && session.customer_details.email) || "").toLowerCase();
  const prev = JSON.parse((await env.DOWNLOADS.get(key)) || "null");
  const rec = prev || { email, firstDownload: time, count: 0, versions: [] };
  rec.lastDownload = time;
  rec.count += 1;
  if (version && !rec.versions.includes(version)) rec.versions.push(version);
  await env.DOWNLOADS.put(key, JSON.stringify(rec));
  if (email && !prev) {
    const ekey = `email:${email}`;
    const list = JSON.parse((await env.DOWNLOADS.get(ekey)) || "[]");
    if (!list.includes(sessionId)) {
      list.push(sessionId);
      await env.DOWNLOADS.put(ekey, JSON.stringify(list));
    }
  }
  return rec;
}

// ---------------------------------------------------------------------------
// Lost download links
// ---------------------------------------------------------------------------
const EMAIL = /^[^\s@<>"]{1,64}@[^\s@<>"]{1,190}\.[A-Za-z]{2,24}$/;
const RESEND_PER_EMAIL = 3;   // emails per address per hour
const RESEND_PER_IP = 10;     // requests per visitor per hour

function resendForm(env, notice = "") {
  return page(env, 200, "Get your download link again", `
    ${notice}
    <p>Enter the email address you used to buy the AetherGuide Campaign. If it matches a purchase, we'll email your download link to that address.</p>
    <form method="post" action="/resend">
      <p><label for="email">Email address</label><br>
      <input id="email" name="email" type="email" autocomplete="email" required maxlength="254"
        style="width:100%;max-width:420px;padding:10px 12px;border-radius:8px;border:1px solid #3a5577;background:#0F1A30;color:#E8F1FB;font:inherit"></p>
      <p style="position:absolute;left:-10000px" aria-hidden="true"><label>Leave this empty <input name="website" tabindex="-1" autocomplete="off"></label></p>
      <p><button class="btn" type="submit" style="border:0;cursor:pointer;font:inherit;font-weight:700">Email my download link</button></p>
    </form>
    <p class="fine">Still stuck? Email ${supportLink(env)} from the address you paid with.</p>`);
}

export async function overLimit(env, key, max) {
  if (!env.DOWNLOADS) return false;
  const n = parseInt((await env.DOWNLOADS.get(key)) || "0", 10);
  if (n >= max) return true;
  await env.DOWNLOADS.put(key, String(n + 1), { expirationTtl: 3600 });
  return false;
}

// Paid campaign purchases made with this email, newest first.
export async function findPurchases(env, email) {
  // Stripe won't combine the email filter with others, so filter the rest here.
  const params = new URLSearchParams({ "customer_details[email]": email, limit: "100" });
  const res = await fetch(`https://api.stripe.com/v1/checkout/sessions?${params}`, {
    headers: { Authorization: `Bearer ${env.STRIPE_SECRET_KEY}` },
  });
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    console.error("Stripe list sessions:", res.status, body.error && body.error.message);
    throw new Error(`Stripe returned ${res.status}`);
  }
  const list = await res.json();
  return (list.data || []).filter((s) => s.status === "complete"
    && (s.payment_status === "paid" || s.payment_status === "no_payment_required")
    && (!env.PAYMENT_LINK_ID || s.payment_link === env.PAYMENT_LINK_ID));
}

export async function sendLinkEmail(env, to, links, purchase = false) {
  const install = `${(env.SITE_URL || "").replace(/\/?$/, "/")}install.html`;
  const intro = purchase
    ? "Thanks for buying the AetherGuide Campaign! Here's your download link. It always gives you the newest version, so keep this email for updates."
    : "Here's your AetherGuide Campaign download link. It always gives you the newest version, so keep this email.";
  const outro = purchase
    ? "Need help installing? Follow the step-by-step guide:"
    : "You asked for this on the AetherGuide site. If you didn't, you can ignore this email. Install help:";
  const items = links.map((l) => `<li><a href="${escapeHtml(l)}">${escapeHtml(l)}</a></li>`).join("");
  const html = `<p>${escapeHtml(intro)}</p>\n<ul>${items}</ul>\n<p>${escapeHtml(outro)} <a href="${escapeHtml(install)}">${escapeHtml(install)}</a></p>`;
  const text = `${intro}\n\n${links.join("\n")}\n\n${outro} ${install}`;
  const subject = purchase ? "Your AetherGuide Campaign download" : "Your AetherGuide Campaign download link";
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: env.MAIL_FROM, to: [to], subject, html, text }),
  });
  if (!res.ok) throw new Error(`Resend returned ${res.status}`);
}

// ---------------------------------------------------------------------------
// Stripe webhook: email the download link when a purchase is paid
// ---------------------------------------------------------------------------
const WEBHOOK_TOLERANCE = 300; // seconds

function hex(buf) {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Checks the Stripe-Signature header (t=...,v1=...) against the raw body.
export async function verifyStripeSignature(payload, header, secret, now = Math.floor(Date.now() / 1000)) {
  if (!header || !secret) return false;
  let t = null;
  const sigs = [];
  for (const piece of header.split(",")) {
    const [k, v] = piece.split("=");
    if (k === "t") t = parseInt(v, 10);
    if (k === "v1" && v) sigs.push(v);
  }
  if (!t || !sigs.length || Math.abs(now - t) > WEBHOOK_TOLERANCE) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = hex(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${t}.${payload}`)));
  return sigs.some((sig) => sig.length === mac.length && [...sig].reduce((d, c, i) => d | (c.charCodeAt(0) ^ mac.charCodeAt(i)), 0) === 0);
}

async function stripeWebhook(request, url, env) {
  if (!env.STRIPE_WEBHOOK_SECRET) return new Response("Webhook not set up", { status: 503 });
  const payload = await request.text();
  if (!(await verifyStripeSignature(payload, request.headers.get("Stripe-Signature"), env.STRIPE_WEBHOOK_SECRET))) {
    return new Response("Bad signature", { status: 400 });
  }
  const event = JSON.parse(payload);
  const wanted = event.type === "checkout.session.completed" || event.type === "checkout.session.async_payment_succeeded";
  const session = event.data && event.data.object;
  if (!wanted || !session) return new Response("Ignored", { status: 200 });
  const paid = session.payment_status === "paid" || session.payment_status === "no_payment_required";
  if (!paid || (env.PAYMENT_LINK_ID && session.payment_link !== env.PAYMENT_LINK_ID)) {
    return new Response("Ignored", { status: 200 });
  }
  const email = session.customer_details && session.customer_details.email;
  if (!email || !env.RESEND_API_KEY || !env.MAIL_FROM) return new Response("No email to send", { status: 200 });
  // Stripe can deliver an event more than once; send one email per purchase.
  const key = `mailed:${session.id}`;
  if (env.DOWNLOADS && (await env.DOWNLOADS.get(key))) return new Response("Already sent", { status: 200 });
  try {
    await sendLinkEmail(env, email, [`${url.origin}/download?session_id=${encodeURIComponent(session.id)}`], true);
  } catch (err) {
    console.error(err);
    return new Response("Email failed; Stripe will retry", { status: 500 });
  }
  if (env.DOWNLOADS) await env.DOWNLOADS.put(key, new Date().toISOString());
  return new Response("Sent", { status: 200 });
}

async function resendLink(request, url, env) {
  if (!env.RESEND_API_KEY || !env.MAIL_FROM) {
    return page(env, 503, "Get your download link again",
      `<p>We can't email links just yet. Email ${supportLink(env)} from the address you paid with and we'll send it.</p>`);
  }
  const form = await request.formData().catch(() => null);
  const email = String((form && form.get("email")) || "").trim();
  const trap = String((form && form.get("website")) || "");
  const sent = `<p><strong>Check your inbox.</strong> If that address bought the campaign, your download link is on its way. It can take a few minutes, and may land in spam.</p>`;
  if (!EMAIL.test(email)) {
    return resendForm(env, `<p><strong>That doesn't look like an email address.</strong> Check it and try again.</p>`);
  }
  if (trap) return page(env, 200, "Get your download link again", sent);   // a bot filled the hidden field

  const ip = request.headers.get("CF-Connecting-IP") || "unknown";
  const lower = email.toLowerCase();
  if (await overLimit(env, `resend-ip:${ip}`, RESEND_PER_IP) || await overLimit(env, `resend:${lower}`, RESEND_PER_EMAIL)) {
    return page(env, 429, "Get your download link again",
      `<p>That's a lot of requests in a short time. Wait an hour and try again, or email ${supportLink(env)}.</p>`);
  }

  // Stripe matches the address as typed; also try it in lower case.
  let purchases = await findPurchases(env, email);
  if (!purchases.length && lower !== email) purchases = await findPurchases(env, lower);
  if (purchases.length) {
    const links = purchases.map((s) => `${url.origin}/download?session_id=${encodeURIComponent(s.id)}`);
    await sendLinkEmail(env, (purchases[0].customer_details && purchases[0].customer_details.email) || email, links);
  }
  // The same answer either way, so the form can't be used to check who bought.
  return page(env, 200, "Get your download link again", sent);
}

function githubHeaders(env, accept) {
  return {
    Authorization: `Bearer ${env.GITHUB_TOKEN}`,
    Accept: accept,
    "User-Agent": "aetherguide-download",
    "X-GitHub-Api-Version": "2022-11-28",
  };
}

function refundLink(env) {
  if (!env.SITE_URL) return "see the refund policy";
  const base = env.SITE_URL.endsWith("/") ? env.SITE_URL : env.SITE_URL + "/";
  return `<a href="${escapeHtml(base)}refunds.html">refund policy</a>`;
}

function freeLink(env) {
  if (!env.SITE_URL) return "";
  const base = env.SITE_URL.endsWith("/") ? env.SITE_URL : env.SITE_URL + "/";
  return `. Get it from the <a href="${escapeHtml(base)}install.html#free">AetherGuide site</a>`;
}

function installLink(env) {
  if (!env.SITE_URL) return "";
  const base = env.SITE_URL.endsWith("/") ? env.SITE_URL : env.SITE_URL + "/";
  return `Stuck? The <a href="${escapeHtml(base)}install.html">step-by-step install guide</a> shows exactly where the folders go and what to check if the campaign doesn't show up.`;
}

// Pack owners can vote on what comes next. The purchase code goes after the
// "#", so it stays in the browser and never reaches the website's server.
function voteLink(env, sessionId) {
  if (!env.SITE_URL) return "";
  const base = env.SITE_URL.endsWith("/") ? env.SITE_URL : env.SITE_URL + "/";
  return `<p>You own a pack, so you can <a href="${escapeHtml(base)}vote.html#code=${encodeURIComponent(sessionId)}">vote on what we build next</a>.</p>`;
}

function supportLink(env) {
  const email = env.SUPPORT_EMAIL || "";
  return email ? `<a href="mailto:${escapeHtml(email)}">${escapeHtml(email)}</a>` : "support";
}

export function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
}

function page(env, status, title, body) {
  const site = env.SITE_URL ? `<p class="fine"><a href="${escapeHtml(env.SITE_URL)}">Back to AetherGuide</a></p>` : "";
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex"><title>${escapeHtml(title)}</title>
<style>
body{margin:0;background:#0B1324;color:#E8F1FB;font:18px/1.55 "Alegreya Sans","Segoe UI",system-ui,sans-serif}
main{max-width:620px;margin:0 auto;padding:64px 24px}
h1{font-family:Cinzel,Georgia,serif;font-weight:600;font-size:2rem;line-height:1.2;margin:0 0 18px}
h2{font-size:1.2rem;margin:32px 0 8px}
a{color:#73D1FF}.fine{color:#9FB3CC;font-size:.95rem}
code{background:rgba(115,209,255,.12);padding:1px 6px;border-radius:4px}
.btn{display:inline-block;background:#FFD161;color:#070C18;font-weight:700;text-decoration:none;padding:13px 24px;border-radius:10px}
.btn:focus-visible,a:focus-visible{outline:2px solid #FFD161;outline-offset:3px}
</style></head>
<body><main><h1>${escapeHtml(title)}</h1>${body}${site}</main></body></html>`;
  return new Response(html, {
    status,
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" },
  });
}
