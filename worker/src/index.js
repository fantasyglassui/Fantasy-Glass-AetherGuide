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
//                              looked up by "session:cs_..." or "email:buyer@example.com"

const SESSION_ID = /^cs_(test|live)_[A-Za-z0-9]{10,200}$/;
const ASSET_NAME = /^AetherGuide_Campaign.*\.zip$/i;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== "GET") {
      return new Response("Method not allowed", { status: 405 });
    }
    try {
      if (url.pathname === "/download") return await downloadPage(url, env);
      if (url.pathname === "/file") return await downloadFile(url, env, ctx);
      if (url.pathname === "/") return Response.redirect(env.SITE_URL || "https://github.com", 302);
      return page(env, 404, "Page not found", "<p>This address doesn't lead anywhere. Use the download link from your purchase.</p>");
    } catch (err) {
      console.error(err);
      return page(env, 502, "Download unavailable",
        `<p>The download service couldn't reach Stripe or GitHub just now. Try again in a minute. If it keeps happening, email ${supportLink(env)}.</p>`);
    }
  },
};

// Returns the paid Checkout Session, or a Response explaining why not.
export async function verifySession(sessionId, env) {
  if (!sessionId || !SESSION_ID.test(sessionId)) {
    return page(env, 400, "That link isn't complete",
      "<p>The download link is missing its purchase code. Use the full link you were sent to after paying.</p>");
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
