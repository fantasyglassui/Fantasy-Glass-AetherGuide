// AetherGuide download service (Cloudflare Worker): the campaign and the guide packs.
//
// Stripe redirects a buyer here after payment:
//   /download?session_id=cs_...          -> checks the purchase is paid, shows one page with a
//                                           download for everything the buyer owns
//   /content?session_id=cs_...           -> checks again, then sends one AetherGuide_Content zip
//                                           holding everything the buyer owns (content.js)
//   /file?session_id=cs_...&pack=<item>  -> checks again, then sends that item's newest zip
//                                           (no pack: the first item the purchase includes,
//                                           so campaign links from before packs still work)
//
// What is sold and which zip each purchase can download is set in products.js:
// each product is one Stripe Payment Link, and each item (the campaign, each
// pack) is a zip on a release of the private campaign repo, so a buyer's link
// always gives the current version.
//
// Settings (see worker/README.md):
//   STRIPE_SECRET_KEY  secret  restricted key: Checkout Sessions read (and write, for
//                              BUNDLE_OWNER_PRICE_ID)
//   GITHUB_TOKEN       secret  fine-grained token, Contents: read, campaign repo only
//   GH_REPO            var     owner/name of the private campaign repo
//   PAYMENT_LINK_ID    var     the campaign's Payment Link (plink_...); with no links set at all,
//                              any paid purchase counts as the campaign
//   PAYMENT_LINK_<PACK>, PAYMENT_LINK_BUNDLE, PAYMENT_LINK_BUNDLE_OWNER
//                      var     the other products' Payment Links (see products.js); empty or
//                              "TODO..." means not on sale
//   BUNDLE_OWNER_PRICE_ID var  optional: the Stripe Price (price_...) of the bundle at the
//                              campaign-owner price. Campaign owners' download page offers it;
//                              the service checks the campaign purchase, then creates the
//                              checkout itself, so only owners can buy it. Needs the key to
//                              have Checkout Sessions: Write.
//   BUNDLE_OWNER_PRICE var     optional: its price as shown, e.g. "$18"
//   BUNDLE_OWNER_URL   var     old: a public buy.stripe.com link for that price (used only
//                              when BUNDLE_OWNER_PRICE_ID isn't set)
//   SITE_URL           var     the public website, for links back
//   SUPPORT_EMAIL      var     shown when something goes wrong
//   DOWNLOADS          KV      optional: records when each purchase first downloads,
//                              looked up by "session:cs_..." or "email:buyer@example.com";
//                              also holds the rate limits for /resend and the update-email
//                              sign-ups ("news:buyer@example.com")
//   RESEND_API_KEY     secret  optional: Resend API key, for emailing download links and updates
//   MAIL_FROM          var     sender for those emails, e.g. "AetherGuide <downloads@fantasyglassui.com>"
//   STRIPE_WEBHOOK_SECRET secret optional: signing secret (whsec_...) of the Stripe webhook that
//                              sends checkout.session.completed to /stripe-webhook; with it, each
//                              buyer is emailed their download link as soon as they've paid
//   NEWS_ADMIN_TOKEN   secret  optional: lets the owner send update emails with POST /admin/news
//
// /votes, /vote -> "Vote on what's next" for pack owners (see votes.js and polls.js);
//                VOTES KV (optional, falls back to DOWNLOADS) holds the votes
//
// /resend      -> a form where a buyer enters their email; a download link for every purchase
//                 made with it is emailed to that address (never shown on screen).
// /updates     -> POST from the download page: turn update emails on or off.
// /unsubscribe -> the one-click unsubscribe link in every update email.
// /admin/news  -> POST, owner only: email everyone who owns an item that it has a new version.

import { ITEMS, PRODUCTS, PRODUCT_META, giftRecipient, grantsOf, itemById, linkMap, productById, productFor, productOf, setting } from "./products.js";

import { castVote, readTotals, votePreflight } from "./votes.js";
import { sharedRoutes } from "./routes.js";
import { corrections } from "./corrections.js";
import { contentItem, itemsIn, partsOf, stitch } from "./content.js";

const SESSION_ID = /^cs_(test|live)_[A-Za-z0-9]{10,200}$/;
const POSTS = new Set(["/resend", "/updates", "/unsubscribe", "/bundle-owner"]);

export default {
  async fetch(request, env, ctx) {
    // Links in pages, emails and Stripe redirects use the public address
    // (DOWNLOAD_URL) even when the request came to the workers.dev one,
    // which keeps working for links people already have.
    const raw = new URL(request.url);
    const url = env.DOWNLOAD_URL ? new URL(raw.pathname + raw.search, env.DOWNLOAD_URL) : raw;
    if (request.method === "POST" && url.pathname === "/stripe-webhook") {
      return await stripeWebhook(request, url, env);
    }
    if (url.pathname === "/vote" || url.pathname === "/votes") {
      return await votes(request, url, env);
    }
    if (url.pathname === "/admin/news") return await adminNews(request, url, env);
    if (url.pathname === "/routes" || url.pathname.startsWith("/routes/")) return await sharedRoutes(request, url, env);
    if (url.pathname === "/corrections" || url.pathname.startsWith("/corrections/")) return await corrections(request, url, env);
    const isPost = request.method === "POST" && POSTS.has(url.pathname);
    if (request.method !== "GET" && !isPost) {
      return new Response("Method not allowed", { status: 405 });
    }
    try {
      if (url.pathname === "/resend") {
        return isPost ? await resendLink(request, url, env) : resendForm(env);
      }
      if (url.pathname === "/updates") {
        return isPost ? await saveUpdates(request, env) : Response.redirect(env.SITE_URL || "https://github.com", 302);
      }
      if (url.pathname === "/unsubscribe") return await unsubscribe(url, env);
      if (url.pathname === "/bundle-owner") {
        return isPost ? await ownerCheckout(request, url, env) : Response.redirect(env.SITE_URL || "https://github.com", 302);
      }
      if (url.pathname === "/download") return await downloadPage(url, env);
      if (url.pathname === "/file") return await downloadFile(url, env, ctx);
      if (url.pathname === "/content") return await downloadContent(url, env, ctx);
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
  if (!isPaid(session)) {
    return page(env, 402, "Payment not finished",
      "<p>This purchase hasn't been paid yet. If you just paid, wait a moment and reload this page.</p>");
  }
  if (isRefunded(session)) {
    return page(env, 410, "This purchase was refunded",
      `<p>This purchase has been refunded, so its download link no longer works. If you think that's a mistake, email ${supportLink(env)}.</p>`);
  }
  if (!productOf(env, session)) {
    return page(env, 403, "Not an AetherGuide purchase",
      `<p>This purchase isn't for the AetherGuide Campaign or one of its packs. If that's a mistake, email ${supportLink(env)}.</p>`);
  }
  return session;
}

function isPaid(session) {
  return session.payment_status === "paid" || session.payment_status === "no_payment_required";
}

function isRefunded(session) {
  const charge = session.payment_intent && session.payment_intent.latest_charge;
  return !!(charge && typeof charge === "object" && (charge.refunded || charge.disputed));
}

// Whose purchase this is: the friend it was given to for a gift, else the buyer.
function emailOf(session) {
  return giftRecipient(session) || buyerEmailOf(session);
}

// Who paid.
function buyerEmailOf(session) {
  return (session && session.customer_details && session.customer_details.email) || "";
}

// A guild pack's seat number from the link (1..seats), or 0.
function seatOf(url, product) {
  const n = parseInt(url.searchParams.get("seat") || "", 10);
  return product && product.seats && n >= 1 && n <= product.seats ? n : 0;
}

// ---------------------------------------------------------------------------
// Finding each item's zip on the campaign repo's releases
// ---------------------------------------------------------------------------

// The version in a zip's name ("AetherGuide_Professions-v1.2.0.zip" -> "v1.2.0"), else the release tag.
export function versionOf(assetName, tag) {
  const m = /-(v?\d+(?:\.\d+)*[A-Za-z0-9.-]*)\.zip$/i.exec(assetName || "");
  return m ? m[1] : tag;
}

// Map of item id -> { asset, version } for the given items. Looks at the
// latest release first (the campaign is always there today); only if an item
// isn't on it, looks through the newest 100 published releases.
export async function findAssets(env, items) {
  const found = new Map();
  const take = (release) => {
    // AetherGuide_Content parts (content.js), from the first release looked at that has them.
    if (!found.content) {
      const parts = partsOf(release);
      if (parts) found.content = parts;
    }
    for (const item of items) {
      if (found.has(item.id)) continue;
      const asset = (release.assets || []).find((a) => item.asset.test(a.name));
      if (asset) found.set(item.id, { asset, version: versionOf(asset.name, release.tag_name) });
    }
  };
  const res = await fetch(`https://api.github.com/repos/${env.GH_REPO}/releases/latest`, {
    headers: githubHeaders(env, "application/vnd.github+json"),
  });
  if (res.ok) take(await res.json());
  else if (res.status !== 404) throw new Error(`GitHub releases returned ${res.status}`);
  if (items.some((i) => !found.has(i.id))) {
    const list = await fetch(`https://api.github.com/repos/${env.GH_REPO}/releases?per_page=100`, {
      headers: githubHeaders(env, "application/vnd.github+json"),
    });
    if (!list.ok) throw new Error(`GitHub releases returned ${list.status}`);
    for (const release of await list.json()) {
      if (!release.draft && !release.prerelease) take(release);
    }
  }
  for (const item of items) {
    if (item.required && !found.has(item.id)) throw new Error(`No release has a ${item.folder} zip`);
  }
  return found;
}

// A release asset's bytes. GitHub answers with a redirect to a short-lived
// signed URL, fetched without our token.
export async function assetBytes(env, asset) {
  let res = await fetch(asset.url, { headers: githubHeaders(env, "application/octet-stream"), redirect: "manual" });
  const location = res.headers.get("Location");
  if (res.status >= 300 && res.status < 400 && location) res = await fetch(location);
  if (!res.ok) throw new Error(`GitHub asset returned ${res.status}`);
  return new Uint8Array(await res.arrayBuffer());
}

// The content manifest (content-parts-<v>.json), or null if it can't be read.
async function contentManifest(env, parts) {
  if (!parts) return null;
  try {
    return JSON.parse(new TextDecoder().decode(await assetBytes(env, parts.json)));
  } catch (err) {
    console.error(err);   // the page falls back to the separate zips
    return null;
  }
}

// ---------------------------------------------------------------------------
// What a buyer owns
// ---------------------------------------------------------------------------

// Everything the buyer of this paid session owns: item id -> the purchase code
// that includes it, plus the product ids. When more than one product is on
// sale, the buyer's other paid purchases with the same email count too, so
// one page shows every pack they own.
export async function ownedBy(env, sessionId, session) {
  const items = new Map();
  const products = [];
  const list = [session];
  const email = emailOf(session);
  if (email && linkMap(env).size > 1) {
    try {
      for (const s of await findPurchases(env, email)) if (s.id !== sessionId) list.push(s);
    } catch (err) {
      console.error(err);   // the page still shows this purchase
    }
  }
  let ownerBundleRefused = false;
  for (const s of list) {
    const sid = s === session ? sessionId : s.id;
    const product = productOf(env, s);
    if (!product) continue;
    if (product.id === "bundle-owner" && !(await ownerBundleAllowed(env, s, list))) {
      ownerBundleRefused = true;
      continue;
    }
    if (!products.includes(product.id)) products.push(product.id);
    for (const id of grantsOf(product)) if (!items.has(id)) items.set(id, sid);
  }
  return { items, products, ownerBundleRefused };
}

// The bundle at the campaign-owner price only counts for campaign owners: a
// purchase with the same email includes the campaign, or the bundle was bought
// from a campaign owner's download page, which passes that campaign purchase
// along as the checkout's client_reference_id (so a different email works too).
const grantsCampaign = (env, s) => grantsOf(productOf(env, s)).includes("campaign");
export async function ownerBundleAllowed(env, bundleSession, purchases) {
  if ((purchases || []).some((s) => s !== bundleSession && grantsCampaign(env, s))) return true;
  const ref = bundleSession.client_reference_id;
  if (ref && SESSION_ID.test(ref)) {
    const campaign = await verifySession(ref, env).catch(() => null);
    if (campaign && !(campaign instanceof Response) && grantsCampaign(env, campaign)) return true;
  }
  if (!purchases) {
    const email = emailOf(bundleSession);
    if (email) {
      try {
        if ((await findPurchases(env, email)).some((s) => grantsCampaign(env, s))) return true;
      } catch (err) {
        console.error(err);
      }
    }
  }
  return false;
}

// What a single purchase lets you download.
async function grantsFor(env, session) {
  const product = productOf(env, session);
  if (product && product.id === "bundle-owner" && !(await ownerBundleAllowed(env, session))) return [];
  return grantsOf(product);
}

async function downloadPage(url, env) {
  const sessionId = url.searchParams.get("session_id");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;

  const product = productOf(env, session);
  // A guild pack seat: that player's page shows the bundle and nothing of the buyer's.
  const seat = seatOf(url, product);
  const { items: owned, products, ownerBundleRefused } = seat
    ? { items: new Map(grantsOf(product).map((id) => [id, sessionId])), products: [product.id], ownerBundleRefused: false }
    : await ownedBy(env, sessionId, session);
  const items = ITEMS.filter((i) => owned.has(i.id));
  const assets = await findAssets(env, items);
  const email = seat ? "" : emailOf(session);
  const gift = !seat && giftRecipient(session);
  const only = items.length === 1 ? items[0] : null;
  const seatParam = seat ? `&seat=${seat}` : "";
  const fileUrl = (item) => `/file?session_id=${encodeURIComponent(owned.get(item.id))}&pack=${encodeURIComponent(item.id)}${seatParam}`;

  // AetherGuide 3.2 and newer: one AetherGuide_Content folder with everything they own.
  const manifest = await contentManifest(env, assets.content);
  const inContent = manifest ? itemsIn(manifest, items) : [];
  const contentUrl = `/content?session_id=${encodeURIComponent(sessionId)}${seatParam}`;

  let downloads;
  let installStep;
  if (inContent.length) {
    const version = manifest.version ? `Version ${escapeHtml(manifest.version)}` : "";
    downloads = `<p>Everything you own is in one download, and it's always the newest version.</p>
    <p><a class="btn" href="${escapeHtml(contentUrl)}">Download AetherGuide_Content</a><span class="fine"> ${version}</span></p>
    <ul class="packs">${items.map((item) => {
      const here = inContent.includes(item);
      return `<li><div><strong>${escapeHtml(item.name)}</strong><br><span class="fine">${escapeHtml(item.blurb || "")}</span></div><div class="get">${here
        ? `<span class="fine">In your download</span>` : `<span class="soon">Not out yet</span><span class="fine">It will be in your download as soon as it is.</span>`}</div></li>`;
    }).join("")}</ul>`;
    installStep = `<li>Unzip the download and put the <code>AetherGuide_Content</code> folder in <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>, next to <code>AetherGuide</code>. Use the <code>_forever_</code> folder, not <code>_retail_</code> or a Classic one. You need AetherGuide 3.2 or newer.</li>
      <li>Had AetherGuide before? Delete the old <code>AetherGuide_Campaign</code> folders and pack folders (like <code>AetherGuide_Gold</code>) from that AddOns folder. In game, AetherGuide lists any that are left.</li>`;
  } else {
    if (only) {
      const a = assets.get(only.id);
      downloads = a
        ? `<p>Your download is ready${a.version ? `: version <strong>${escapeHtml(a.version)}</strong>` : ""}.</p>
      <p><a class="btn" href="${escapeHtml(fileUrl(only))}">Download ${only.kind === "campaign" ? "the campaign" : "the pack"}</a></p>`
        : `<p><strong>${escapeHtml(only.name)}</strong> isn't out yet. It will be here, on this page, as soon as it is.</p>`;
    } else {
      downloads = `<p>Here's everything you own. Each download gives you the newest version.</p>
      <ul class="packs">${items.map((item) => {
        const a = assets.get(item.id);
        const action = a
          ? `<a class="btn" href="${escapeHtml(fileUrl(item))}">Download</a><span class="fine">${a.version ? `Version ${escapeHtml(a.version)}` : ""}</span>`
          : `<span class="soon">Not out yet</span><span class="fine">It will be here as soon as it is.</span>`;
        return `<li><div><strong>${escapeHtml(item.name)}</strong><br><span class="fine">${escapeHtml(item.blurb || "")}</span></div><div class="get">${action}</div></li>`;
      }).join("")}</ul>`;
    }

    // The campaign unzips to several folders (AetherGuide_Campaign and its route families).
    const folderName = (i) => (i.folderCount > 1
      ? `all ${i.folderCount} <code>${escapeHtml(i.folder)}</code> folders`
      : `<code>${escapeHtml(i.folder)}</code>`);
    const shown = items.filter((i) => assets.has(i.id));
    const folders = shown.map(folderName);
    const folderText = shown.length > 1
      ? `${folders.slice(0, -1).join(", ")} and ${folders[folders.length - 1]}${shown[shown.length - 1].folderCount > 1 ? "" : " folders"}`
      : folders.length ? (shown[0].folderCount > 1 ? folders[0] : `the ${folders[0]} folder`) : "the <code>AetherGuide_Campaign</code> folders";
    installStep = `<li>Unzip the download${folders.length > 1 ? "s" : ""} and put ${folderText} in <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>. Use the <code>_forever_</code> folder, not <code>_retail_</code> or a Classic one.</li>`;
  }
  const start = only && only.start ? `click the guide name and ${only.start}` : "click the guide name and pick a route";
  const title = seat ? `Your AetherGuide downloads (guild seat ${seat} of ${product.seats})`
    : items.length > 1 ? "Your AetherGuide downloads"
      : gift ? `A gift for you: ${(only || product).name}` : `Thanks for buying ${(only || product).title}`;
  // The guild pack buyer's page lists every seat link to hand out.
  const seatLinks = product && product.seats && !seat
    ? `<h2>Seat links for your guild</h2>
    <p>Give each player one link. Each is that player's own download page for the Complete bundle; it doesn't show your other purchases.</p>
    <ol>${Array.from({ length: product.seats }, (_, i) => {
      const u = `${url.origin}/download?session_id=${encodeURIComponent(sessionId)}&seat=${i + 1}`;
      return `<li><a href="${escapeHtml(u)}">${escapeHtml(u)}</a></li>`;
    }).join("")}</ol>`
    : "";
  const notice = url.searchParams.get("news") === "on"
    ? `<p class="saved" role="status"><strong>Saved.</strong> We'll email you when something you own gets a new version.</p>`
    : url.searchParams.get("news") === "off"
      ? `<p class="saved" role="status"><strong>Saved.</strong> You won't get update emails.</p>` : "";

  const refusedNote = ownerBundleRefused
    ? `<p class="saved" role="status"><strong>About your bundle:</strong> the Complete bundle at the campaign owner price is for people who own the AetherGuide Campaign, and we couldn't find a campaign purchase for ${email ? escapeHtml(email) : "this purchase"}. If you bought the campaign with another email address, email ${supportLink(env)} and we'll link them up; if not, we'll refund the bundle.</p>`
    : "";

  return page(env, 200, title, `
    ${notice}${refusedNote}${downloads}${seatLinks}
    <p class="fine">Downloading gives you the ${items.length > 1 ? "files" : only && only.kind === "pack" ? "pack" : "campaign"} straight away. After you've downloaded it, refunds are for problems we can't fix, not changes of mind (${refundLink(env)}).</p>
    <p><strong>Bookmark this page.</strong> It's your download link, and it always gives you the newest version, so come back here for updates.</p>
    ${seat ? "" : bundleOffer(env, owned, email)}
    ${seat ? "" : await newsForm(env, sessionId, email, products)}
    <p>Questions, tips and news: join <a href="https://discord.gg/qeSMwQWyPR">our Discord</a>.</p>${voteLink(env, sessionId)}
    <h2>Install</h2>
    <ol>
      <li>Install the free AetherGuide add-on first${freeLink(env)}.</li>
      ${installStep}
      <li>Restart WoW. At character select, click AddOns and tick AetherGuide and ${inContent.length ? "AetherGuide - Content" : items.length > 1 ? "everything you downloaded" : only && only.kind === "pack" ? "the pack" : "the Complete Campaign"}.</li>
      <li>In game, type <code>/ag</code>, ${start}.</li>
    </ol>
    <p>${installLink(env)}</p>
    <p class="fine">Lost this page? <a href="/resend">Get your download links emailed to you</a>: one for everything you bought with your email address.</p>
    ${email ? `<p class="fine">Purchased with ${escapeHtml(email)}.</p>` : ""}`);
}

// The bundle at the campaign-owner price, for campaign owners who don't own every pack yet.
function bundleOffer(env, owned, email) {
  if (!owned.has("campaign")) return "";
  const missing = ITEMS.filter((i) => i.kind === "pack" && !owned.has(i.id));
  if (!missing.length) return "";
  const price = setting(env, "BUNDLE_OWNER_PRICE");
  const intro = `<div class="offer"><h2>Every pack, at the campaign owner price</h2>
    <p>You own the campaign, so the Complete bundle costs you less${price ? `: <strong>${escapeHtml(price)}</strong>` : ""}. It gives you every guide pack, and every pack we add later.</p>`;
  if (/^price_/.test(setting(env, "BUNDLE_OWNER_PRICE_ID"))) {
    // The service checks the campaign purchase and creates the checkout (ownerCheckout).
    return `${intro}
    <form method="post" action="/bundle-owner"><input type="hidden" name="session_id" value="${escapeHtml(owned.get("campaign"))}">
    <button class="btn btn-quiet" type="submit">Get the Complete bundle</button></form></div>`;
  }
  const base = setting(env, "BUNDLE_OWNER_URL");
  if (!/^https:\/\//.test(base)) return "";
  // Old setup: a public Payment Link, with the campaign purchase as client_reference_id.
  const params = new URLSearchParams({ client_reference_id: owned.get("campaign") });
  if (email) params.set("prefilled_email", email);
  const link = `${base}${base.includes("?") ? "&" : "?"}${params}`;
  return `${intro}
    <p><a class="btn btn-quiet" href="${escapeHtml(link)}">Get the Complete bundle</a></p></div>`;
}

// POST /bundle-owner (session_id = a campaign purchase): checks that purchase
// is paid and includes the campaign, then creates a Checkout Session for the
// bundle at the owner price and sends the buyer to it. The session carries the
// campaign purchase (client_reference_id) and the product (metadata), so the
// download page knows what it is and still checks the buyer owns the campaign.
export async function ownerCheckout(request, url, env) {
  const priceId = setting(env, "BUNDLE_OWNER_PRICE_ID");
  if (!/^price_/.test(priceId)) {
    return page(env, 404, "Not available", "<p>The bundle at the campaign owner price isn't on sale right now.</p>");
  }
  const form = await request.formData().catch(() => null);
  const sessionId = form && String(form.get("session_id") || "");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;
  const { items: owned } = await ownedBy(env, sessionId, session);
  if (!owned.has("campaign")) {
    return page(env, 403, "This price is for campaign owners",
      `<p>The Complete bundle at the campaign owner price is for people who own the AetherGuide Campaign, and this purchase doesn't include it. The bundle at the full price is on <a href="${escapeHtml(siteBase(env))}">the website</a>.</p>`);
  }
  if (ITEMS.every((i) => i.kind !== "pack" || owned.has(i.id))) {
    return page(env, 409, "You already own every pack",
      `<p>Everything in the Complete bundle is already yours. <a href="/download?session_id=${escapeHtml(encodeURIComponent(sessionId))}">Back to your downloads</a>.</p>`);
  }
  const campaignSession = owned.get("campaign");
  const params = new URLSearchParams({
    mode: "payment",
    "line_items[0][price]": priceId,
    "line_items[0][quantity]": "1",
    "managed_payments[enabled]": "true",
    success_url: `${url.origin}/download?session_id={CHECKOUT_SESSION_ID}`,
    cancel_url: `${url.origin}/download?session_id=${encodeURIComponent(sessionId)}`,
    client_reference_id: campaignSession,
    [`metadata[${PRODUCT_META}]`]: "bundle-owner",
    "metadata[campaign_session]": campaignSession,
  });
  const email = emailOf(session);
  if (email) params.set("customer_email", email);
  const res = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      "Content-Type": "application/x-www-form-urlencoded",
      "Stripe-Version": "2025-03-31.basil",
      // One checkout per campaign purchase per few minutes, if the button is pressed twice.
      "Idempotency-Key": `bundle-owner-${campaignSession}-${Math.floor(Date.now() / 300000)}`,
    },
    body: params,
  });
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    console.error("Stripe create session:", res.status, body.error && body.error.message);
    throw new Error(`Stripe returned ${res.status}`);
  }
  const created = await res.json();
  if (!created.url) throw new Error("Stripe returned 502");
  return Response.redirect(created.url, 303);
}

async function downloadFile(url, env, ctx) {
  const sessionId = url.searchParams.get("session_id");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;

  const grants = await grantsFor(env, session);
  const itemId = url.searchParams.get("pack") || grants[0];
  const item = itemById(itemId);
  if (!item || !grants.includes(item.id)) {
    return page(env, 403, "Not part of this purchase",
      `<p>This purchase doesn't include that download. <a href="/download?session_id=${escapeHtml(encodeURIComponent(sessionId))}">Go back to your download page</a> to see everything you own.</p>`);
  }
  const found = (await findAssets(env, [item])).get(item.id);
  if (!found) {
    return page(env, 404, "Not out yet",
      `<p>${escapeHtml(item.name)} isn't out yet. It will be on your download page as soon as it is.</p>`);
  }
  const { asset, version } = found;
  // Keep a record for refund requests; never let it hold up or break the download.
  const label = item.kind === "campaign" ? version : `${item.id} ${version}`;
  const seat = seatOf(url, productOf(env, session));
  const record = recordDownload(env, seat ? `${sessionId}#seat${seat}` : sessionId, session, label).catch((err) => console.error(err));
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

// GET /content: one AetherGuide_Content zip with everything the buyer owns
// (every paid purchase with their email, like the download page), stitched
// from the release's content parts (content.js).
async function downloadContent(url, env, ctx) {
  const sessionId = url.searchParams.get("session_id");
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;
  const product = productOf(env, session);
  const seat = seatOf(url, product);
  const owned = seat
    ? new Map(grantsOf(product).map((id) => [id, sessionId]))
    : (await ownedBy(env, sessionId, session)).items;
  const items = ITEMS.filter((i) => owned.has(i.id));
  const back = `/download?session_id=${escapeHtml(encodeURIComponent(sessionId))}${seat ? `&seat=${seat}` : ""}`;
  const parts = (await findAssets(env, items)).content;
  const manifest = await contentManifest(env, parts);
  const inside = manifest ? itemsIn(manifest, items) : [];
  if (!inside.length) {
    return page(env, 404, "Not out yet",
      `<p>The one-folder download isn't ready yet. <a href="${back}">Go back to your download page</a> for your downloads.</p>`);
  }
  const bin = await assetBytes(env, parts.bin);
  const zip = stitch(manifest, bin, new Set(inside.map(contentItem)));
  const label = `content ${manifest.version} ${inside.map((i) => i.id).join(",")}`;
  const record = recordDownload(env, seat ? `${sessionId}#seat${seat}` : sessionId, session, label).catch((err) => console.error(err));
  if (ctx && ctx.waitUntil) ctx.waitUntil(record);
  else await record;
  return new Response(zip, {
    headers: {
      "Content-Type": "application/zip",
      "Content-Disposition": `attachment; filename="AetherGuide_Content-${String(manifest.version).replace(/[^A-Za-z0-9.-]/g, "")}.zip"`,
      "Cache-Control": "no-store",
    },
  });
}

// Records each download in KV: "session:<id>" holds the first and latest download
// time, the count and versions (packs as "<pack> <version>"); "email:<address>"
// lists that buyer's purchases.
export async function recordDownload(env, sessionId, session, version, now = new Date()) {
  if (!env.DOWNLOADS) return null;
  const key = `session:${sessionId}`;
  const time = now.toISOString();
  const email = emailOf(session).toLowerCase();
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
// Lost download links ("Find my purchases")
// ---------------------------------------------------------------------------
const EMAIL = /^[^\s@<>"]{1,64}@[^\s@<>"]{1,190}\.[A-Za-z]{2,24}$/;
const RESEND_PER_EMAIL = 3;   // emails per address per hour
const RESEND_PER_IP = 10;     // requests per visitor per hour

function resendForm(env, notice = "") {
  return page(env, 200, "Get your download link again", `
    ${notice}
    <p>Enter the email address you used to buy the AetherGuide Campaign, a guide pack or the Complete bundle. If it matches a purchase, we'll email a download link for everything you bought with it to that address.</p>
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

// Paid, not refunded purchases of anything we sell made with this email, newest first.
export async function findPurchases(env, email) {
  // Stripe won't combine the email filter with others, so filter the rest here.
  const params = new URLSearchParams({ "customer_details[email]": email, limit: "100" });
  params.append("expand[]", "data.payment_intent.latest_charge");
  const res = await fetch(`https://api.stripe.com/v1/checkout/sessions?${params}`, {
    headers: { Authorization: `Bearer ${env.STRIPE_SECRET_KEY}` },
  });
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    console.error("Stripe list sessions:", res.status, body.error && body.error.message);
    throw new Error(`Stripe returned ${res.status}`);
  }
  const list = await res.json();
  const lower = String(email).toLowerCase();
  const usable = (s) => s && s.status === "complete" && isPaid(s) && !isRefunded(s) && productOf(env, s);
  // Gifts this address bought for someone else belong to the friend.
  const found = (list.data || []).filter((s) => usable(s) && emailOf(s).toLowerCase() === lower);
  // Gifts given to this address (saved when the gift was paid).
  if (env.DOWNLOADS) {
    const ids = JSON.parse((await env.DOWNLOADS.get(`gifts:${lower}`)) || "[]");
    for (const id of ids) {
      if (found.some((s) => s.id === id)) continue;
      const r = await fetch(`https://api.stripe.com/v1/checkout/sessions/${encodeURIComponent(id)}?expand[]=payment_intent.latest_charge`, {
        headers: { Authorization: `Bearer ${env.STRIPE_SECRET_KEY}` },
      });
      if (!r.ok) continue;
      const g = await r.json();
      if (usable(g) && giftRecipient(g) === lower) found.push(g);
    }
  }
  return found;
}

// Emails download links. `links` are URLs (campaign purchases, as before) or
// { url, product } with the product each link is for.
export async function sendLinkEmail(env, to, links, purchase = false) {
  const install = `${(env.SITE_URL || "").replace(/\/?$/, "/")}install.html`;
  const items = links.map((l) => (typeof l === "string" ? { url: l, product: PRODUCTS[0] } : { ...l, product: l.product || PRODUCTS[0] }));
  const names = [...new Set(items.map((i) => i.product.name))];
  const one = names.length === 1 ? items[0].product : null;
  let intro;
  if (purchase) {
    intro = `Thanks for buying ${one ? one.title : "AetherGuide"}! Here's your download link. It always gives you the newest version, so keep this email for updates.`;
  } else if (one && items.length === 1) {
    intro = `Here's your ${one.name} download link. It always gives you the newest version, so keep this email.`;
  } else {
    intro = "Here are your AetherGuide download links, one for each purchase made with this address. Each page lists everything you own, and always gives you the newest version, so keep this email.";
  }
  const outro = purchase
    ? "Need help installing? Follow the step-by-step guide:"
    : "You asked for this on the AetherGuide site. If you didn't, you can ignore this email. Install help:";
  const label = (i) => (one ? "" : `${i.product.name}: `);
  const lis = items.map((i) => `<li>${escapeHtml(label(i))}<a href="${escapeHtml(i.url)}">${escapeHtml(i.url)}</a></li>`).join("");
  const html = `<p>${escapeHtml(intro)}</p>\n<ul>${lis}</ul>\n<p>${escapeHtml(outro)} <a href="${escapeHtml(install)}">${escapeHtml(install)}</a></p>`;
  const text = `${intro}\n\n${items.map((i) => label(i) + i.url).join("\n")}\n\n${outro} ${install}`;
  const subject = purchase ? `Your ${one ? one.name : "AetherGuide"} download`
    : one ? `Your ${one.name} download link` : "Your AetherGuide download links";
  await sendEmail(env, { to: [to], subject, html, text });
}

// A gift: the friend gets their download link, the buyer a note that it went.
export async function sendGiftEmails(env, session, product, link) {
  const to = giftRecipient(session);
  const from = buyerEmailOf(session);
  if (env.DOWNLOADS) {
    const key = `gifts:${to}`;
    const ids = JSON.parse((await env.DOWNLOADS.get(key)) || "[]");
    if (!ids.includes(session.id)) { ids.push(session.id); await env.DOWNLOADS.put(key, JSON.stringify(ids)); }
  }
  const install = `${(env.SITE_URL || "").replace(/\/?$/, "/")}install.html`;
  const intro = `${from ? `${from} sent you` : "Someone sent you"} ${product.title} for World of Warcraft: Forever, as a gift. Here's your download link. It always gives you the newest version, so keep this email.`;
  await sendEmail(env, {
    to: [to],
    subject: `A gift for you: ${product.name}`,
    html: `<p>${escapeHtml(intro)}</p>\n<p><a href="${escapeHtml(link)}">${escapeHtml(link)}</a></p>\n<p>Install help: <a href="${escapeHtml(install)}">${escapeHtml(install)}</a></p>`,
    text: `${intro}\n\n${link}\n\nInstall help: ${install}`,
  });
  if (from && from.toLowerCase() !== to) {
    const note = `Your gift of ${product.title} is on its way to ${to}. We've emailed them their own download link. If they can't find it, they can get it again at the "Find my purchases" link on the AetherGuide site with that address.`;
    await sendEmail(env, { to: [from], subject: `Your gift was sent: ${product.name}`, html: `<p>${escapeHtml(note)}</p>`, text: note });
  }
}

// A guild pack: the buyer gets one seat link per player to hand out.
export async function sendGuildEmail(env, to, product, link) {
  const seats = Array.from({ length: product.seats }, (_, i) => `${link}&seat=${i + 1}`);
  const intro = `Thanks for buying ${product.title}! Give each player one of these links. Each one is that player's own download page for the Complete bundle, and always gives the newest version.`;
  const outro = `Your own page, with every seat link on it: ${link}`;
  await sendEmail(env, {
    to: [to],
    subject: `Your ${product.name} seat links`,
    html: `<p>${escapeHtml(intro)}</p>\n<ol>${seats.map((u) => `<li><a href="${escapeHtml(u)}">${escapeHtml(u)}</a></li>`).join("")}</ol>\n<p>${escapeHtml(outro)}</p>`,
    text: `${intro}\n\n${seats.map((u, i) => `Seat ${i + 1}: ${u}`).join("\n")}\n\n${outro}`,
  });
}

async function sendEmail(env, message) {
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: env.MAIL_FROM, ...message }),
  });
  if (!res.ok) throw new Error(`Resend returned ${res.status}`);
}

async function resendLink(request, url, env) {
  if (!env.RESEND_API_KEY || !env.MAIL_FROM) {
    return page(env, 503, "Get your download link again",
      `<p>We can't email links just yet. Email ${supportLink(env)} from the address you paid with and we'll send it.</p>`);
  }
  const form = await request.formData().catch(() => null);
  const email = String((form && form.get("email")) || "").trim();
  const trap = String((form && form.get("website")) || "");
  const sent = `<p><strong>Check your inbox.</strong> If that address bought the campaign, a pack or the bundle, your download links are on their way: one for each purchase. It can take a few minutes, and may land in spam.</p>`;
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
    const links = purchases.map((s) => ({
      url: `${url.origin}/download?session_id=${encodeURIComponent(s.id)}`,
      product: productOf(env, s),
    }));
    await sendLinkEmail(env, emailOf(purchases[0]) || email, links);
  }
  // The same answer either way, so the form can't be used to check who bought.
  return page(env, 200, "Get your download link again", sent);
}

// ---------------------------------------------------------------------------
// Stripe webhook: email the download link when a purchase is paid
// ---------------------------------------------------------------------------
const WEBHOOK_TOLERANCE = 300; // seconds

function hex(buf) {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function sameText(a, b) {
  a = String(a); b = String(b);
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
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
  return sigs.some((sig) => sameText(sig, mac));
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
  const product = productOf(env, session);
  if (!isPaid(session) || !product) return new Response("Ignored", { status: 200 });
  const email = emailOf(session);
  if (!email || !env.RESEND_API_KEY || !env.MAIL_FROM) return new Response("No email to send", { status: 200 });
  // Stripe can deliver an event more than once; send one email per purchase.
  const key = `mailed:${session.id}`;
  if (env.DOWNLOADS && (await env.DOWNLOADS.get(key))) return new Response("Already sent", { status: 200 });
  const link = `${url.origin}/download?session_id=${encodeURIComponent(session.id)}`;
  try {
    if (giftRecipient(session)) {
      await sendGiftEmails(env, session, product, link);
    } else if (product.seats) {
      await sendGuildEmail(env, email, product, link);
    } else {
      await sendLinkEmail(env, email, [{ url: link, product }], true);
    }
  } catch (err) {
    console.error(err);
    return new Response("Email failed; Stripe will retry", { status: 500 });
  }
  if (env.DOWNLOADS) await env.DOWNLOADS.put(key, new Date().toISOString());
  return new Response("Sent", { status: 200 });
}

// ---------------------------------------------------------------------------
// Update emails: opt in on the download page, one-click unsubscribe, owner sends
// ---------------------------------------------------------------------------
// KV "news:<email>" = { email, token, since, products, link, sent }:
//   products  the product ids the buyer owned when they last saved or visited
//             (a bundle covers packs added later, since it's kept as "bundle")
//   link      the purchase code of their download page, for the link in the email
//   token     random, in the unsubscribe link
//   sent      "<item>@<version>" already emailed, so a repeated send skips them
const newsKey = (email) => `news:${String(email).toLowerCase()}`;

async function getNews(env, email) {
  if (!env.DOWNLOADS || !email) return null;
  return JSON.parse((await env.DOWNLOADS.get(newsKey(email))) || "null");
}

async function newsForm(env, sessionId, email, products) {
  if (!env.DOWNLOADS || !email) return "";
  let rec = null;
  try {
    rec = await getNews(env, email);
    // Keep what they own up to date, e.g. after buying a pack.
    if (rec && (products.some((p) => !rec.products.includes(p)) || rec.link !== sessionId)) {
      rec.products = [...new Set([...rec.products, ...products])];
      rec.link = sessionId;
      await env.DOWNLOADS.put(newsKey(email), JSON.stringify(rec));
    }
  } catch (err) {
    console.error(err);
  }
  return `<form class="news" method="post" action="/updates">
      <h2>News when something updates</h2>
      <input type="hidden" name="session_id" value="${escapeHtml(sessionId)}">
      <p><label><input type="checkbox" name="news" value="on"${rec ? " checked" : ""}> Email me at ${escapeHtml(email)} when something I own gets a new version, with what changed.</label></p>
      <p><button class="btn btn-quiet" type="submit">Save</button></p>
      <p class="fine">Only for updates, never adverts. Every email has a link to stop them in one click.</p>
    </form>`;
}

async function saveUpdates(request, env) {
  const form = await request.formData().catch(() => null);
  const sessionId = String((form && form.get("session_id")) || "");
  const on = String((form && form.get("news")) || "") === "on";
  const session = await verifySession(sessionId, env);
  if (session instanceof Response) return session;
  const email = emailOf(session);
  if (!env.DOWNLOADS || !email) {
    return page(env, 503, "Update emails aren't available",
      `<p>We can't save that just now. Email ${supportLink(env)} and we'll add you by hand.</p>`);
  }
  const back = (state) => new Response(null, {
    status: 303,
    headers: { Location: `/download?session_id=${encodeURIComponent(sessionId)}&news=${state}`, "Cache-Control": "no-store" },
  });
  if (!on) {
    await env.DOWNLOADS.delete(newsKey(email));
    return back("off");
  }
  const { products } = await ownedBy(env, sessionId, session);
  const prev = await getNews(env, email);
  const rec = prev || { email: email.toLowerCase(), token: crypto.randomUUID(), since: new Date().toISOString(), products: [], sent: [] };
  rec.products = [...new Set([...rec.products, ...products])];
  rec.link = sessionId;
  await env.DOWNLOADS.put(newsKey(email), JSON.stringify(rec));
  return back("on");
}

// GET from the email's link or POST from a mail app's one-click button (RFC 8058).
async function unsubscribe(url, env) {
  const email = String(url.searchParams.get("e") || "");
  const token = String(url.searchParams.get("t") || "");
  const rec = EMAIL.test(email) ? await getNews(env, email) : null;
  if (rec && token && sameText(rec.token, token)) await env.DOWNLOADS.delete(newsKey(email));
  // The same answer either way, so the link can't be used to check who signed up.
  return page(env, 200, "You're unsubscribed",
    `<p>You won't get any more update emails at ${EMAIL.test(email) ? escapeHtml(email) : "this address"}.</p>
    <p>Changed your mind? Tick the box on your download page to turn them back on.</p>`);
}

function json(status, body) {
  return new Response(JSON.stringify(body, null, 2), {
    status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

const NEWS_MAX = 40;   // emails per call: stays well inside a Worker's request limits

// POST /admin/news with "Authorization: Bearer <NEWS_ADMIN_TOKEN>" and JSON
//   { "item": "professions", "version": "v1.1.0", "changes": ["...", "..."], "dryRun": true }
// Emails everyone signed up who owns the item. Each person gets one email per
// item and version, so call it again until "more" is false.
async function adminNews(request, url, env) {
  if (!setting(env, "NEWS_ADMIN_TOKEN")) return new Response("Not found", { status: 404 });
  if (request.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const auth = request.headers.get("Authorization") || "";
  if (!sameText(auth, `Bearer ${env.NEWS_ADMIN_TOKEN}`)) return json(401, { error: "Wrong or missing token" });
  if (!env.DOWNLOADS) return json(503, { error: "The DOWNLOADS KV namespace isn't bound" });

  const body = await request.json().catch(() => null);
  const item = body && itemById(body.item);
  if (!item) return json(400, { error: `"item" must be one of: ${ITEMS.map((i) => i.id).join(", ")}` });
  const version = String((body && body.version) || "").trim();
  if (!/^[A-Za-z0-9._-]{1,40}$/.test(version)) return json(400, { error: '"version" is required, e.g. "v1.2.0"' });
  let changes = body.changes;
  if (typeof changes === "string") changes = changes.split("\n");
  changes = (Array.isArray(changes) ? changes : []).map((c) => String(c).replace(/^\s*[*-]\s*/, "").trim()).filter(Boolean);
  if (!changes.length || changes.length > 40 || changes.some((c) => c.length > 600)) {
    return json(400, { error: '"changes" is required: a list of what changed, in plain words (at most 40 lines)' });
  }
  const dryRun = !!body.dryRun;
  if (!dryRun && (!env.RESEND_API_KEY || !env.MAIL_FROM)) return json(503, { error: "RESEND_API_KEY and MAIL_FROM aren't set" });
  const max = Math.max(1, Math.min(parseInt(body.max, 10) || NEWS_MAX, 200));

  const mark = `${item.id}@${version}`;
  const result = { item: item.id, version, dryRun, owners: 0, sent: 0, alreadySent: 0, failed: 0, more: false };
  let cursor;
  do {
    const page_ = await env.DOWNLOADS.list({ prefix: "news:", cursor });
    for (const { name } of page_.keys) {
      const rec = JSON.parse((await env.DOWNLOADS.get(name)) || "null");
      if (!rec || !rec.email) continue;
      const owns = (rec.products || []).some((p) => grantsOf(productById(p)).includes(item.id));
      if (!owns) continue;
      result.owners += 1;
      if ((rec.sent || []).includes(mark)) { result.alreadySent += 1; continue; }
      if (dryRun) continue;
      if (result.sent >= max) { result.more = true; continue; }
      try {
        await sendNewsEmail(env, url, rec, item, version, changes);
        rec.sent = [...(rec.sent || []), mark].slice(-100);
        await env.DOWNLOADS.put(name, JSON.stringify(rec));
        result.sent += 1;
      } catch (err) {
        console.error(err);
        result.failed += 1;
      }
    }
    cursor = page_.list_complete ? undefined : page_.cursor;
  } while (cursor);
  return json(200, result);
}

async function sendNewsEmail(env, url, rec, item, version, changes) {
  const download = `${url.origin}/download?session_id=${encodeURIComponent(rec.link)}`;
  const stop = `${url.origin}/unsubscribe?e=${encodeURIComponent(rec.email)}&t=${encodeURIComponent(rec.token)}`;
  const intro = `${item.name} ${version} is out. Here's what changed:`;
  const get = "Get it from your download page, then replace the old folder in AddOns with the new one and restart WoW:";
  const why = "You get this because you asked for update emails on your AetherGuide download page.";
  const html = `<p>${escapeHtml(intro)}</p>\n<ul>${changes.map((c) => `<li>${escapeHtml(c)}</li>`).join("")}</ul>\n`
    + `<p>${escapeHtml(get)} <a href="${escapeHtml(download)}">${escapeHtml(download)}</a></p>\n`
    + `<p style="color:#666;font-size:13px">${escapeHtml(why)} <a href="${escapeHtml(stop)}">Stop these emails</a>.</p>`;
  const text = `${intro}\n\n${changes.map((c) => `* ${c}`).join("\n")}\n\n${get}\n${download}\n\n${why}\nStop these emails: ${stop}`;
  await sendEmail(env, {
    to: [rec.email],
    subject: `${item.name} ${version} is out`,
    html, text,
    headers: { "List-Unsubscribe": `<${stop}>`, "List-Unsubscribe-Post": "List-Unsubscribe=One-Click" },
  });
}

// ---------------------------------------------------------------------------
// Pages
// ---------------------------------------------------------------------------

function githubHeaders(env, accept) {
  return {
    Authorization: `Bearer ${env.GITHUB_TOKEN}`,
    Accept: accept,
    "User-Agent": "aetherguide-download",
    "X-GitHub-Api-Version": "2022-11-28",
  };
}

function siteBase(env) {
  return env.SITE_URL.endsWith("/") ? env.SITE_URL : env.SITE_URL + "/";
}

function refundLink(env) {
  if (!env.SITE_URL) return "see the refund policy";
  return `<a href="${escapeHtml(siteBase(env))}refunds.html">refund policy</a>`;
}

function freeLink(env) {
  if (!env.SITE_URL) return "";
  return `. Get it from the <a href="${escapeHtml(siteBase(env))}install.html#free">AetherGuide site</a>`;
}

function installLink(env) {
  if (!env.SITE_URL) return "";
  return `Stuck? The <a href="${escapeHtml(siteBase(env))}install.html">step-by-step install guide</a> shows exactly where the folders go and what to check if the campaign doesn't show up.`;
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
.btn{display:inline-block;background:#FFD161;color:#070C18;font-weight:700;text-decoration:none;padding:13px 24px;border-radius:10px;border:0;cursor:pointer;font:inherit;font-weight:700}
.btn-quiet{background:transparent;color:#FFD161;border:1px solid rgba(255,209,97,.6);padding:10px 20px}
.btn:focus-visible,a:focus-visible,input:focus-visible{outline:2px solid #FFD161;outline-offset:3px}
.packs{list-style:none;margin:18px 0;padding:0}
.packs li{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px 20px;padding:16px 0;border-top:1px solid rgba(115,209,255,.18)}
.packs li:last-child{border-bottom:1px solid rgba(115,209,255,.18)}
.packs .get{display:flex;align-items:center;gap:12px}
.packs .btn{padding:9px 18px}
.soon{color:#FFD161;border:1px dashed currentColor;padding:3px 9px;font-size:.8rem;font-weight:700;letter-spacing:.06em;text-transform:uppercase}
.offer{margin:28px 0;padding:4px 20px 8px;border:1px solid rgba(255,209,97,.55);border-radius:10px;background:rgba(20,26,40,.75)}
.offer h2{margin-top:16px}
.news{margin:28px 0}
.news input[type=checkbox]{width:18px;height:18px;vertical-align:-3px;margin-right:8px;accent-color:#FFD161}
.saved{border-left:2px solid #73D1FF;padding:4px 0 4px 14px}
</style></head>
<body><main><h1>${escapeHtml(title)}</h1>${body}${site}</main></body></html>`;
  return new Response(html, {
    status,
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" },
  });
}
