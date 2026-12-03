// What the download service sells and what each purchase lets a buyer download.
//
// ITEMS are the downloads: the campaign and each guide pack. Each one is a zip
// attached to a release in the private campaign repo (GH_REPO). The service
// takes the newest release that has a zip whose name matches the item's
// `asset` pattern: by default the add-on folder name, then "-", the version and
// ".zip" (for example AetherGuide_Professions-v1.0.0.zip). Packs live in the
// campaign repo under packs/<folder>/, so `folder` must match that folder name.
//
// PRODUCTS are what Stripe sells. Each product is one Stripe Payment Link,
// whose ID (plink_...) is set in wrangler.toml under the variable named in
// `link`. A product lists the items it includes in `grants`:
//   ["campaign"]  just those items
//   "all"         every item, including packs added later
//   "packs"       every guide pack (not the campaign), including packs added later
//
// A Payment Link variable that is empty or still says "TODO" is ignored, so a
// product isn't sold until its link is filled in.
//
// Prices marked "TODO" are placeholders for the owner to confirm; the real
// price is whatever the Stripe Payment Link charges. The speed, alt and
// hardcore-safe routes and the dungeon quest bundles are inside the campaign
// add-on (same zip as the campaign), so they aren't separate items.

export const ITEMS = [
  {
    id: "campaign",
    name: "AetherGuide Campaign",
    title: "the AetherGuide Campaign",
    folder: "AetherGuide_Campaign",
    // From 2.0 the campaign zip holds six folders: AetherGuide_Campaign and its
    // five route families (AetherGuide_Campaign_Campaign, _Speed, _Alt, _Hardcore, _Dungeon).
    folderCount: 6,
    // The campaign's zip has always been found this way; keep it.
    asset: /^AetherGuide_Campaign.*\.zip$/i,
    blurb: "Every route from level 12 to 60 for Alliance and Horde, plus the speed, alt and hardcore-safe routes and the dungeon quest bundles.",
    start: "pick a route under Complete Campaign (12-60)",
    price: "$15",
    // A missing campaign zip is a fault worth reporting, not "coming soon".
    required: true,
  },
  {
    id: "professions",
    name: "Professions pack",
    title: "the Professions pack",
    folder: "AetherGuide_Professions",
    blurb: "Gathering and crafting professions, step by step.",
    price: "TODO $6-8",
  },
  {
    id: "endgame",
    name: "Endgame pack",
    title: "the Endgame pack",
    folder: "AetherGuide_Endgame",
    blurb: "Attunements, Mount Hyjal, reputations and raid prep at 60.",
    price: "TODO $6-8",
  },
  {
    id: "dungeons_classes",
    name: "Dungeons and classes pack",
    title: "the Dungeons and classes pack",
    folder: "AetherGuide_DungeonsAndClasses",
    blurb: "Dungeon walkthroughs, and when to train and which class quests to do.",
    price: "TODO $6-8",
  },
  {
    id: "forever_extras",
    name: "Forever extras pack",
    title: "the Forever extras pack",
    folder: "AetherGuide_ForeverExtras",
    blurb: "Forever's own additions along your route, like Waylaid Crates, Craftsman's Writs and library books.",
    price: "TODO $4-5",
    // OWNER: "bundle-only" = only in the Complete bundle (no Payment Link of its
    // own); "soon" = shown as coming soon on the site and not sold on its own yet.
    // Delete the line to sell it on its own like the other packs.
    sale: "bundle-only",
  },
].map((item) => ({
  kind: item.id === "campaign" ? "campaign" : "pack",
  asset: new RegExp(`^${item.folder.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?:[-_.].*)?\\.zip$`, "i"),
  ...item,
}));

export const PRODUCTS = [
  // The campaign's live link is already in wrangler.toml as PAYMENT_LINK_ID.
  { id: "campaign", name: "AetherGuide Campaign", title: "the AetherGuide Campaign", link: "PAYMENT_LINK_ID", grants: ["campaign"] },
  // One product per pack sold on its own (not "bundle-only" or "soon").
  ...ITEMS.filter((i) => i.kind === "pack" && !i.sale).map((i) => ({
    id: i.id, name: i.name, title: i.title,
    link: `PAYMENT_LINK_${i.id.toUpperCase()}`, grants: [i.id],
  })),
  // The Complete bundle: the campaign and every pack, now and later. OWNER: price about $30.
  { id: "bundle", name: "AetherGuide Complete bundle", title: "the AetherGuide Complete bundle", link: "PAYMENT_LINK_BUNDLE", grants: "all", price: "TODO $30" },
  // The same bundle for people who already own the campaign: every pack, now
  // and later, at a lower price ($18). It has no public buy link: a campaign
  // owner's download page asks the service, which checks they own the campaign
  // and then creates the checkout (BUNDLE_OWNER_PRICE_ID, see index.js).
  { id: "bundle-owner", name: "AetherGuide Complete bundle (campaign owner price)", title: "the AetherGuide Complete bundle", link: "PAYMENT_LINK_BUNDLE_OWNER", grants: "packs", price: "$18" },
];

// A setting from wrangler.toml, or "" while it's empty or still a TODO placeholder.
export function setting(env, name) {
  const v = String((env && env[name]) || "").trim();
  return /^todo/i.test(v) ? "" : v;
}

// Payment Link ID -> product, for every product whose link is filled in.
export function linkMap(env) {
  const map = new Map();
  for (const p of PRODUCTS) {
    for (const id of setting(env, p.link).split(",").map((s) => s.trim())) {
      if (/^plink_/.test(id)) map.set(id, p);
    }
  }
  return map;
}

// The product a purchase is for, or null if it isn't one of ours. With no
// Payment Links set at all, every paid purchase counts as the campaign (as
// the service has always worked).
export function productFor(env, paymentLink) {
  const map = linkMap(env);
  if (!map.size) return PRODUCTS[0];
  return map.get(paymentLink) || null;
}

// The product a Checkout Session is for: its Payment Link, or for a checkout
// the service created itself (the owner-price bundle), the product it put in
// the session's metadata. Only this service's secret key can set metadata, so
// a buyer can't add it.
export const PRODUCT_META = "aetherguide_product";
export function productOf(env, session) {
  if (!session) return null;
  const meta = session.metadata && session.metadata[PRODUCT_META];
  if (meta && !session.payment_link) return productById(meta);
  return productFor(env, session.payment_link);
}

// The item IDs a product includes, in catalogue order.
export function grantsOf(product) {
  if (!product) return [];
  if (product.grants === "all") return ITEMS.map((i) => i.id);
  if (product.grants === "packs") return ITEMS.filter((i) => i.kind === "pack").map((i) => i.id);
  return ITEMS.filter((i) => product.grants.includes(i.id)).map((i) => i.id);
}

export function itemById(id) {
  return ITEMS.find((i) => i.id === id) || null;
}

export function productById(id) {
  return PRODUCTS.find((p) => p.id === id) || null;
}
