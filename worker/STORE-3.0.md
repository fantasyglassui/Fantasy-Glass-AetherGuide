# 3.0 store: what to set up in the live Stripe account

**Done on Dec 3, 2026** (live account acct_1Uh79tCoMGuAGN3W): the $29 bundle
price and link, the $14 owner price, the gift link, both guild packs and all
eight new packs, with the same settings as the existing links (Managed
Payments, automatic tax, redirect to the download page; the gift link shows a
confirmation message instead). The IDs are in wrangler.toml and site/index.html.
Group and duo became part of the campaign in 3.1: its link (plink_1UiXSJCoMGuAGN3WBqnG8VaW) is deactivated and its product archived.
Short sessions became part of the campaign in 3.2: its link (plink_1UiXVTCoMGuAGN3WgfJDU3y1) is deactivated and its product archived.
Left for you: deactivate the old $30 bundle link (plink_1UiD9zCoMGuAGN3WXR1sDWwh)
once 3.0 is live, and the optional launch offer (step 5).

The gift link was made in the dashboard, so its field key is
`yourfriendsemailgetsthedownloadlink` (from its label); the Worker accepts that
key as well as `giftemail`.

Only the Stripe sandbox is connected to Claude, so these steps are for the
owner, in the live dashboard. Copy the settings of your existing live links
(Managed Payments, product tax code, after-payment redirect to the download
page) for each new link.

The sandbox already has all of this, for testing:

| What | Sandbox price | Sandbox Payment Link |
|---|---|---|
| Complete bundle | $29 `price_1UiSKBCqDVuM5r1XoX8yA1Te` | `plink_1UiSL0CqDVuM5r1XqDlxeWNf` |
| Complete bundle, as a gift | same price | `plink_1UiSKzCqDVuM5r1XEs0XnsLk` |
| Owner bundle | $14 `price_1UiSKBCqDVuM5r1XVyFw8LB0` | none (the service makes the checkout) |
| Guild pack, 5 players | $99 `price_1UiSJyCqDVuM5r1XRilz0CLO` | `plink_1UiSL1CqDVuM5r1XOp10Bil0` |
| Guild pack, 10 players | $179 `price_1UiSKACqDVuM5r1Xgr6dtvGe` | `plink_1UiSL1CqDVuM5r1X3vzO8W2n` |

## In the live dashboard

1. **Bundle at $29.** On the Complete bundle product, add a new one-time
   price of $29. A Payment Link's price can't be changed, so make a new
   Payment Link with it, then deactivate the old $30 link (keep it: purchases
   made through it still count). Put both IDs in wrangler.toml, new first:
   `PAYMENT_LINK_BUNDLE = "plink_new,plink_1UiD9zCoMGuAGN3WXR1sDWwh"`, and the
   new buy.stripe.com URL in `bundleUrl` on site/index.html.
2. **Owner bundle at $14.** Add a $14 one-time price to the owner bundle
   product. Paste its `price_...` ID into `BUNDLE_OWNER_PRICE_ID` and set
   `BUNDLE_OWNER_PRICE = "$14"` in wrangler.toml. No link needed.
3. **Gift link.** A new Payment Link for the $29 bundle price with one custom
   field: type Text, key `giftemail`, label "Your friend's email (they get
   the download link)", required. After payment: show a confirmation page
   ("Your friend's download link is on its way"), not the redirect, so the
   buyer doesn't land on the friend's page. Add its ID after a comma in
   `PAYMENT_LINK_BUNDLE`, and its URL in `giftUrl` on the site.
4. **Guild packs.** Two products, "AetherGuide Guild pack (5 players)" $99
   and "(10 players)" $179, each with a Payment Link that redirects to the
   download page like the others. IDs into `PAYMENT_LINK_GUILD5` /
   `PAYMENT_LINK_GUILD10`, URLs into `guild5Url` / `guild10Url` on the site.
5. **Launch offer (optional).** A promotion code that takes the bundle to $25
   for release week: a $4-off coupon limited to the bundle product, with
   "Allow promotion codes" turned on for the bundle link.
6. **New packs.** Each 3.0 pack gets a product and Payment Link only when
   its zip is released. Prices: Group and duo, Gold maker, Battlegrounds $7;
   Mounts and pets, Explorer and achievements, Treasure and rare hunter,
   World events $5; Short sessions $3. Then remove the
   pack's `sale: "soon"` line in src/products.js and add
   `PAYMENT_LINK_<ID>`.

Instead of editing the files by hand, give the IDs and addresses to
`python3 worker/set_live_links.py` (run it with no arguments for how): it fills
in wrangler.toml, products.js and the site's links, and rebuilds the translated
pages. Run it again as you make more links.

Then redeploy the Worker (`npx wrangler deploy` in worker/).
