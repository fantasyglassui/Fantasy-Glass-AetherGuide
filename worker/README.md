# Selling the campaign: setup

How a purchase works:

1. A buyer clicks **Buy the campaign** on the website and pays on Stripe's checkout page.
2. Stripe sends them to the download service with their purchase code.
3. The download service asks Stripe whether that purchase is paid. If it is, it shows a download page.
4. **Download the campaign** sends the zip from the newest release in the private campaign repo.

The buyer's link keeps working, so bookmarking it is how they get updates. Nobody can download without a paid purchase code, and the private repo stays private.

You need: a Stripe account, a free Cloudflare account, and about 30 minutes. Do the steps in order.

## 1. Make a campaign release

In the private campaign repo, push a version tag:

```
git tag v1.15.0
git push origin v1.15.0
```

The release workflow builds `AetherGuide_Campaign-v1.15.0.zip` and attaches it to a release. Check the repo's Releases page to confirm the zip is there.

## 2. Create a GitHub token for downloads

GitHub → Settings → Developer settings → Fine-grained tokens → **Generate new token**:

- **Repository access:** Only select repositories → `Fantasy-Glass-AetherGuide-Campaign`
- **Permissions:** Repository permissions → Contents → **Read-only**
- **Expiration:** as long as you're comfortable with. When it expires, downloads stop until you set a new one (step 4).

Copy the token. You'll paste it in step 4.

## 3. Create a Stripe key the service can use

Stripe dashboard → Developers → API keys → **Create restricted key**:

- **Checkout Sessions:** Write (Write includes Read; the service creates the checkout for the bundle at the campaign-owner price. With Read only, everything else works and that button shows an error.)
- **PaymentIntents:** Read
- **Charges:** Read (so refunded or disputed purchases can't download)
- Everything else: None

Copy the key (`rk_live_...`). Use test mode first if you want to try it with Stripe's test cards.

## 4. Put the download service on Cloudflare

Install Node.js, then from this `worker` folder:

```
npx wrangler login
npx wrangler secret put STRIPE_SECRET_KEY    # paste the rk_... key
npx wrangler secret put GITHUB_TOKEN         # paste the GitHub token
npx wrangler deploy
```

`deploy` prints the service's address, like `https://aetherguide-download.<your-name>.workers.dev`. Write it down.

**Deploying without Node.js:** on GitHub, **Actions → Deploy store → Run workflow** runs the store's tests and deploys. It needs a Cloudflare API token (Cloudflare dashboard → My Profile → API Tokens → Create token → the "Edit Cloudflare Workers" template) saved in this repo as the secret `CLOUDFLARE_API_TOKEN` (Settings → Secrets and variables → Actions). If the token can see more than one Cloudflare account, also save the account ID as `CLOUDFLARE_ACCOUNT_ID`. The secrets above (`STRIPE_SECRET_KEY` and so on) stay in Cloudflare; set them once with `wrangler secret put` as shown.

`SUPPORT_EMAIL` in `wrangler.toml` is already set to email-forwarding@fantasyglassui.com; change it there if buyers should contact a different address.

## 5. Create the Stripe Payment Link

Stripe dashboard → Payment Links → **New**:

- **Product:** AetherGuide Campaign, your price, one-time.
- **After payment:** choose **Don't show confirmation page** and redirect to:

  ```
  https://aetherguide-download.<your-name>.workers.dev/download?session_id={CHECKOUT_SESSION_ID}
  ```

  Type `{CHECKOUT_SESSION_ID}` exactly like that. Stripe replaces it with the buyer's purchase code.

Create the link, then:

- Copy its ID (`plink_...`, from the link's page in the dashboard) into `PAYMENT_LINK_ID` in `wrangler.toml` and run `npx wrangler deploy` again. Only purchases from this link can download.
- Copy its URL (`https://buy.stripe.com/...`) for the next step.

## 6. Fill in and publish the website

In `site/index.html`, near the bottom, fill in:

```js
const SITE = {
  curseforgeUrl: "https://www.curseforge.com/wow/addons/<your-project>",
  buyUrl: "https://buy.stripe.com/<your-link>",
  price: "$15",
};
```

The price ($15) and support email are already filled in.

Then in the public repo: Settings → Pages → Source: **Deploy from a branch**, branch `gh-pages`, folder `/ (root)`. Merge to `main` and the **Publish website** workflow puts the site at `https://aetherguide.fantasyglassui.com/`. The site uses the custom domain `aetherguide.fantasyglassui.com`: a CNAME record at GoDaddy (`aetherguide` → `fantasyglassui.github.io`), the domain set under Settings → Pages → Custom domain, and `site/CNAME`, which keeps it when the workflow republishes the gh-pages branch.

## 7. Test a purchase

With Stripe in test mode (a test-mode key in step 3, and a test-mode Payment Link), buy with card `4242 4242 4242 4242`, any future date and any CVC. You should land on the download page and get the zip. Then switch the key and link to live mode.

## Releasing an update

Push a new tag in the campaign repo (`v1.16.0`). Every buyer's link now gives the new zip. Tell buyers through your usual channels (Discord, the CurseForge page) to download again from their link.

### One AetherGuide_Content folder (AetherGuide 3.2 and newer)

From the campaign release that attaches `content-parts-<version>.json` and `content-parts-<version>.bin` (the campaign repo's release workflow does, through `tools/build_content.py`), the download page has one button: **Download AetherGuide_Content**. It goes to `/content`, which builds a zip with everything that buyer owns (the campaign, every pack they bought) as one add-on folder, `AetherGuide_Content`, and sends it. Each item is a module inside that folder, and AetherGuide 3.2 loads it when it's needed. Owned items that aren't in the parts yet show as "Not out yet". `src/content.js` explains how the zip is put together; nothing is compressed in the Worker.

Until a release has the parts, the page offers the separate zips as before, and `/file` links keep working for old emails.

## Sales tax

Stripe Payment Links can calculate and collect sales tax and VAT if you turn on Stripe Tax for the link. Whether you need to depends on where you and your buyers are; check with an accountant.

## Refunds

The refund policy is at `site/refunds.html`: a full refund within 14 days for any reason, and after that only if the campaign doesn't work and can't be fixed.

To refund, open the payment in the Stripe dashboard and click **Refund**. The buyer's download link stops working as soon as the refund (or a chargeback) goes through.

## Emailing the link at purchase

With a Stripe webhook, each buyer is emailed their download link the moment they've paid, so closing the browser tab doesn't lose it. It uses the same Resend setup as lost links (below).

1. Stripe (live) → Developers → Webhooks → **Add destination**: events `checkout.session.completed` and `checkout.session.async_payment_succeeded`, endpoint `https://aetherguide-download.<your-name>.workers.dev/stripe-webhook`.
2. Open the new destination and reveal its **Signing secret** (`whsec_...`).
3. Cloudflare → Workers → `aetherguide-download` → Settings → Variables and Secrets: add a **Secret** `STRIPE_WEBHOOK_SECRET` with it.

The service checks Stripe's signature, only emails paid purchases from one of the Payment Links in `wrangler.toml` (the campaign, a pack or the bundle), and sends one email per purchase even if Stripe delivers the event twice.

## Lost links

Buyers can get their links emailed again at `/resend` on the download service ("Find my purchases", linked from the site's FAQ and install guide). They enter an email; every paid, not refunded purchase made with it (the campaign, each pack, the bundle) gets its download link in one email to that address, each named by product. The page gives the same answer either way, so it can't be used to check who bought, and it's limited to 3 emails per address and 10 requests per visitor per hour (counted in the `DOWNLOADS` KV namespace).

Setup, once:

1. Make a free account at [resend.com](https://resend.com) and add the domain `fantasyglassui.com` (Domains → Add domain).
2. Add the DNS records Resend shows (a DKIM `TXT` record, and an `MX` and `TXT` on the `send` subdomain) at GoDaddy. They don't touch the existing email forwarding. Wait for Resend to show the domain as verified.
3. Resend → API Keys → create a key with **Sending access** for that domain.
4. Cloudflare → Workers → `aetherguide-download` → Settings → Variables and Secrets: add a **Secret** `RESEND_API_KEY` with the key, and a **Text** variable `MAIL_FROM` = `AetherGuide <downloads@fantasyglassui.com>`.

Until both are set, `/resend` tells buyers to email you instead.

To send a link by hand: find the payment in the Stripe dashboard under Payments, open its Checkout Session, and send them:

```
https://aetherguide-download.<your-name>.workers.dev/download?session_id=<the cs_... ID>
```

## Download records (for refund requests)

The service records each download in a Cloudflare KV namespace bound as `DOWNLOADS` (`aetherguide-downloads`). The refund policy says refunds after downloading are only for problems that can't be fixed, and this record is how you check.

To look up a buyer: Cloudflare dashboard → Storage & Databases → KV → `aetherguide-downloads` → search for the key `email:<their address>` (lowercase). Its value lists their purchase codes. Then open `session:<purchase code>` to see `firstDownload`, `lastDownload`, `count` and `versions`. No key means that purchase hasn't been downloaded.

Recording never blocks a download: if KV is unavailable, the buyer still gets the zip.

## Vote on what's next (pack owners)

Pack owners vote on which pack or fix comes first, on `site/vote.html`. The page talks to two routes on the download service:

- `GET /votes`: the polls and their totals, as JSON. Anyone can read them.
- `POST /vote`: casts a vote, with JSON `{ "poll": "...", "option": "...", "code": "<download link or cs_... code>" }`.

The purchase code is checked with Stripe exactly like a download (paid, not refunded or disputed, from `PAYMENT_LINK_ID`), so only buyers can vote; knowing someone's email isn't enough. Each buyer gets one vote per poll, stored under a hash of their purchase email (so two purchases with one address still count once, and no email is stored in the vote). Voting again changes the vote. Vote attempts are limited to 20 per visitor per hour. The download page links to the vote page with the buyer's code already filled in (after the `#`, so it never reaches the website's server).

The polls are in `src/polls.js`: a question, the options, and when the poll opens and closes. To start a new poll, add one with a new `id` and redeploy. Keep old polls in the list: their results stay readable. Don't rename an option's `id` once voting has started (its text can change).

Setup, once:

1. Optional but tidier: Cloudflare → Storage & Databases → KV → create a namespace `aetherguide-votes`, and add it to `wrangler.toml` as:

   ```toml
   [[kv_namespaces]]
   binding = "VOTES"
   id = "<the namespace id>"
   ```

   Without it, votes go in the `DOWNLOADS` namespace under keys starting `vote:`.
2. `SITE_URL` must be the website's address (it already is): the service only accepts votes sent from that site. To try the page from somewhere else, add a Text variable `VOTE_ORIGINS` with that origin, e.g. `http://localhost:8000`.
3. `npx wrangler deploy`. Until then, the vote page says "Voting opens soon".

To read the results, open `https://aetherguide-download.<your-name>.workers.dev/votes`.

## Shared routes and corrections (community)

Two community features keep their data in the `DOWNLOADS` namespace and need no setup beyond a deploy:

- **Shared routes** (`src/routes.js`, `site/routes.html`, approval on `site/routes-admin.html`). A route is checked on arrival with the add-on's own rules (`src/ag2.js`, the JavaScript copy of `RouteCodec.lua`), so a broken or cut-off route is refused with the reason. Admin token: `ROUTES_ADMIN_TOKEN`, or `NEWS_ADMIN_TOKEN` if that isn't set.
- **Corrections** (`src/corrections.js`, `site/corrections/`, review on `site/corrections-admin.html`). Players say where a guide step is wrong, with a form or by pasting `/ag report show` from the game. Nothing shows on the site until you confirm it; confirmed ones say "Fix coming", and "Mark fixed" with a version says "Fixed in 4.5.1". The sender's name and pasted reports never show on the site. Admin token: `CORRECTIONS_ADMIN_TOKEN`, or `NEWS_ADMIN_TOKEN` if that isn't set.

Both limit how many a visitor can send in an hour, and ignore forms a bot filled in (a hidden field).

`src/ag2.js` is also what the website's route studio uses: `site-src/studio/build.py` copies it to `site/ag2.js`. `test/ag2.test.mjs` checks it against routes the add-on's Lua code wrote (`lua5.1 worker/test/ag2_cases.lua > worker/test/ag2_cases.txt` from the repo root after changing `RouteCodec.lua`).

Until you deploy (`npx wrangler deploy`), the Corrections page can't send, and Shared routes keeps the old checks.

## Guide packs and the Complete bundle

The service sells several products and shows **one download page with everything a buyer owns**. Opening any of a buyer's links lists the campaign and every pack bought with the same email address, each with its own download button. Old campaign links keep working exactly as before.

What is sold is set in `src/products.js`:

- **Items** are the downloads: the campaign and each guide pack. Each pack lives in the campaign repo under `packs/<Folder>/` (for example `packs/AetherGuide_Professions/`).
- **Products** are what Stripe sells, one Payment Link each. A product includes some items: a pack includes itself, the Complete bundle includes everything (packs added later too), and the campaign-owner bundle includes every pack.

| Product | Includes | Payment Link setting in `wrangler.toml` | Price (to confirm) |
|---|---|---|---|
| AetherGuide Campaign | the campaign (with the speed, alt and hardcore-safe routes and dungeon quest bundles inside it) | `PAYMENT_LINK_ID` (already live) | $15 |
| Professions pack | `AetherGuide_Professions` | `PAYMENT_LINK_PROFESSIONS` | $6-8 |
| Endgame pack | `AetherGuide_Endgame` | `PAYMENT_LINK_ENDGAME` | $6-8 |
| Dungeons and classes pack | `AetherGuide_DungeonsAndClasses` | `PAYMENT_LINK_DUNGEONS_CLASSES` | $6-8 |
| Forever extras pack | `AetherGuide_ForeverExtras` | none: bundle only for now (`sale: "bundle-only"` in products.js) | $4-5 |
| Complete bundle | everything, now and later | `PAYMENT_LINK_BUNDLE` | about $30 |
| Complete bundle, campaign-owner price | every pack, now and later | `BUNDLE_OWNER_PRICE_ID` (no public link) | $18 |

A setting that is empty or still starts with `TODO` is ignored, so a product isn't sold (and the service behaves exactly as before) until its link is filled in.

### What to create in Stripe

Nothing has been created in Stripe. Create these Payment Links (Stripe dashboard → Payment Links → **New**), each a one-time price, with **After payment → Don't show confirmation page** and the same redirect as the campaign:

```
https://aetherguide-download.<your-name>.workers.dev/download?session_id={CHECKOUT_SESSION_ID}
```

1. **Professions pack** (product "AetherGuide Professions pack", $6-8) → its `plink_...` into `PAYMENT_LINK_PROFESSIONS`.
2. **Endgame pack** (product "AetherGuide Endgame pack", $6-8) → `PAYMENT_LINK_ENDGAME`.
3. **Dungeons and classes pack** (product "AetherGuide Dungeons and classes pack", $6-8) → `PAYMENT_LINK_DUNGEONS_CLASSES`.
4. **Complete bundle** (product "AetherGuide Complete bundle", about $30) → `PAYMENT_LINK_BUNDLE`.
5. **Complete bundle, campaign-owner price**: a product with one $18 price and no Payment Link (or a deactivated one). Put the price's ID (`price_...`, on the product's page) in `BUNDLE_OWNER_PRICE_ID` and the price as shown in `BUNDLE_OWNER_PRICE`. Campaign owners' download page has a "Get the Complete bundle" button; it sends their campaign purchase to the service (`POST /bundle-owner`), which checks it's paid, not refunded and includes the campaign, then creates the checkout with Managed Payments, their email filled in, the campaign purchase as `client_reference_id` and `metadata[aetherguide_product]=bundle-owner`. Nobody else can start that checkout, so nobody pays $18 by mistake. The download page still checks campaign ownership for this product. `PAYMENT_LINK_BUNDLE_OWNER` and `BUNDLE_OWNER_URL` are the old setup (a public link); with `BUNDLE_OWNER_PRICE_ID` set, the link isn't offered, but a purchase made through it still counts.
6. Only if you decide to sell Forever extras on its own: a **Forever extras pack** link ($4-5); remove its `sale` line in `src/products.js` and add `PAYMENT_LINK_FOREVER_EXTRAS`.

Then `npx wrangler deploy`, and on the website (`site/index.html`, the `SITE` settings near the bottom) paste each link's `https://buy.stripe.com/...` URL into `packs.<id>.url` and `bundleUrl`, and confirm the prices. A pack with no URL shows "Coming soon".

The webhook needs nothing new: it already listens for `checkout.session.completed`, and now emails buyers of any of these links.

### Releasing a pack

The service finds each item's zip on the campaign repo's releases. It looks at the latest release first, and if the item isn't there, at the newest 100 published releases (drafts and pre-releases are skipped). A pack's zip must be named after its folder, a dash, the version and `.zip`:

```
AetherGuide_Professions-v1.0.0.zip
```

It can be on its own release (tag `professions-v1.0.0`, say) or on the same release as the campaign. The campaign zip is found as before (`AetherGuide_Campaign*.zip`). The campaign repo's release workflow only packages the campaign today, so a workflow (or a manual upload) that zips `packs/<Folder>/` as `<Folder>-<version>.zip` is needed before the first pack goes on sale. Until a pack has a zip, its owners see "Not out yet" in its place.

## Update emails

Buyers can tick **Email me when something I own gets a new version** on their download page. That saves `news:<email>` in the `DOWNLOADS` KV namespace: their address, what they own, their download link and a random unsubscribe token. Unticking deletes it, and every update email has a one-click unsubscribe link (also as a `List-Unsubscribe` header, so mail apps show their own unsubscribe button).

Nothing is ever sent automatically. To send, once:

```
npx wrangler secret put NEWS_ADMIN_TOKEN    # paste a long random password, e.g. from a password manager
```

Then, when a new version is out, try a dry run first (it counts who would get it and sends nothing):

```
curl -X POST https://aetherguide-download.<your-name>.workers.dev/admin/news \
  -H "Authorization: Bearer <NEWS_ADMIN_TOKEN>" -H "Content-Type: application/json" \
  -d '{"item":"professions","version":"v1.1.0","changes":["New: Leatherworking to 300.","Fixed a wrong herb spot in Feralas."],"dryRun":true}'
```

Remove `"dryRun":true` to send. `item` is `campaign`, `professions`, `endgame`, `dungeons_classes` or `forever_extras`; `changes` is what changed, in plain words (the same lines as the changelog). It emails everyone signed up who owns that item, including bundle owners. It sends at most 40 emails per call and answers with `"more": true` when there are more: call it again with the same body until `more` is false. Each person gets each version once, so calling again never sends twice. Without `NEWS_ADMIN_TOKEN` set, `/admin/news` doesn't exist.
