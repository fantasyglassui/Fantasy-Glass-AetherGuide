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

- **Checkout Sessions:** Read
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

The service checks Stripe's signature, only emails paid purchases from the campaign's Payment Link, and sends one email per purchase even if Stripe delivers the event twice.

## Lost links

Buyers can get their link emailed again at `/resend` on the download service (linked from the site's FAQ and install guide). They enter an email; if it matches a paid campaign purchase in Stripe, the download link is emailed to that address. The page gives the same answer either way, so it can't be used to check who bought, and it's limited to 3 emails per address and 10 requests per visitor per hour (counted in the `DOWNLOADS` KV namespace).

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
