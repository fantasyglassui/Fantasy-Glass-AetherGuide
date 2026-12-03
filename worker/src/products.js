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
    price: "$7",
  },
  {
    id: "endgame",
    name: "Endgame pack",
    title: "the Endgame pack",
    folder: "AetherGuide_Endgame",
    blurb: "Attunements, Mount Hyjal, reputations and raid prep at 60.",
    price: "$7",
  },
  {
    id: "dungeons_classes",
    name: "Dungeons and classes pack",
    title: "the Dungeons and classes pack",
    folder: "AetherGuide_DungeonsAndClasses",
    blurb: "Dungeon walkthroughs, and when to train and which class quests to do.",
    price: "$7",
  },
  {
    id: "forever_extras",
    name: "Forever extras pack",
    title: "the Forever extras pack",
    folder: "AetherGuide_ForeverExtras",
    blurb: "Forever's own additions along your route, like Waylaid Crates, Craftsman's Writs and library books.",
    price: "$4",
    // OWNER: "bundle-only" = only in the Complete bundle (no Payment Link of its
    // own); "soon" = shown as coming soon on the site and not sold on its own yet.
    // Delete the line to sell it on its own like the other packs.
    sale: "bundle-only",
  },
  // 3.0 packs. Each stays "soon" (shown as coming soon, not sold on its own)
  // until its zip is on a campaign release; then delete its `sale` line and
  // add its PAYMENT_LINK_<ID> in wrangler.toml. Bundle owners get each one
  // on their download page the moment its zip is released.
  { id: "group_duo", name: "Group and duo pack", title: "the Group and duo pack", folder: "AetherGuide_GroupDuo",
    blurb: "A route built around dungeons and group quests, for friends leveling together.", price: "$7", sale: "soon" },
  { id: "gold", name: "Gold maker pack", title: "the Gold maker pack", folder: "AetherGuide_Gold",
    blurb: "Farming loops, crafts and what to sell where, at every level range.", price: "$7", sale: "soon" },
  { id: "battlegrounds", name: "Battlegrounds pack", title: "the Battlegrounds pack", folder: "AetherGuide_Battlegrounds",
    blurb: "Battlegrounds mixed into your route where they pay best, and gear for the 19, 29 and 39 brackets.", price: "$7", sale: "soon" },
  { id: "short_sessions", name: "Short sessions pack", title: "the Short sessions pack", folder: "AetherGuide_ShortSessions",
    blurb: "The campaign cut into one-hour pieces that each end at an inn.", price: "$3", sale: "soon" },
  { id: "mounts_pets", name: "Mounts and pets pack", title: "the Mounts and pets pack", folder: "AetherGuide_MountsPets",
    blurb: "Class mounts and rare quest pets, with the chains in order.", price: "$5", sale: "soon" },
  { id: "explorer", name: "Explorer and achievements pack", title: "the Explorer and achievements pack", folder: "AetherGuide_Explorer",
    blurb: "Every zone explored, the lore quest lines and Forever's achievements, grouped so you finish several each trip.", price: "$5", sale: "soon" },
  { id: "treasure", name: "Treasure and rare hunter pack", title: "the Treasure and rare hunter pack", folder: "AetherGuide_Treasure",
    blurb: "Chests, rare monsters and their drops, in a loop for each zone.", price: "$5", sale: "soon" },
  { id: "world_events", name: "World events pack", title: "the World events pack", folder: "AetherGuide_WorldEvents",
    blurb: "Elemental Invasions and Forever's other events: where to be and what they give.", price: "$5", sale: "soon" },
  { id: "skyborne", name: "Skyborne journey pack", title: "the Skyborne journey pack", folder: "AetherGuide_Skyborne",
    blurb: "The Zephras Isle story carried on through the zones that suit the Skyborne best.", price: "$5", sale: "soon" },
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
  // The Complete bundle: the campaign and every pack, now and later.
  { id: "bundle", name: "AetherGuide Complete bundle", title: "the AetherGuide Complete bundle", link: "PAYMENT_LINK_BUNDLE", grants: "all", price: "$29" },
  // The same bundle for people who already own the campaign: every pack, now
  // and later, at a lower price ($14: the campaign plus this adds up to the bundle). It has no public buy link: a campaign
  // owner's download page asks the service, which checks they own the campaign
  // and then creates the checkout (BUNDLE_OWNER_PRICE_ID, see index.js).
  { id: "bundle-owner", name: "AetherGuide Complete bundle (campaign owner price)", title: "the AetherGuide Complete bundle", link: "PAYMENT_LINK_BUNDLE_OWNER", grants: "packs", price: "$14" },
  // Guild packs: the Complete bundle for several players in one purchase. The
  // buyer's download page lists one seat link per player to hand out; each
  // seat's page shows only the bundle, never the buyer's other purchases.
  { id: "guild5", name: "AetherGuide Guild pack (5 players)", title: "the AetherGuide Guild pack", link: "PAYMENT_LINK_GUILD5", grants: "all", seats: 5, price: "$99" },
  { id: "guild10", name: "AetherGuide Guild pack (10 players)", title: "the AetherGuide Guild pack", link: "PAYMENT_LINK_GUILD10", grants: "all", seats: 10, price: "$179" },
];

// Gifts: a Payment Link with a text field whose key is "giftemail" ("Your
// friend's email address"). Put a gift link's ID in the same variable as the
// product it gives, after a comma: PAYMENT_LINK_BUNDLE = "plink_buy,plink_gift".
// The friend gets the download email, and the purchase belongs to them: it's
// on their download page and their /resend, not the buyer's.
export const GIFT_FIELD = "giftemail";
const GIFT_EMAIL = /^[^\s@<>"]{1,64}@[^\s@<>"]{1,190}\.[A-Za-z]{2,24}$/;
export function giftRecipient(session) {
  const fields = (session && session.custom_fields) || [];
  const f = fields.find((x) => x && x.key === GIFT_FIELD);
  const v = f && f.text && String(f.text.value || "").trim();
  return v && GIFT_EMAIL.test(v) ? v.toLowerCase() : "";
}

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
