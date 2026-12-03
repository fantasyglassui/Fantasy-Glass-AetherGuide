"""Put the live Stripe Payment Links for 3.0 into the store and the website.

After making each link in the live Stripe dashboard (worker/STORE-3.0.md), copy
two things from its page: the link's ID (plink_...) and its address
(https://buy.stripe.com/...). Then run, from the repo root, with only the ones
you've made so far (run it again later for the rest):

    python3 worker/set_live_links.py \\
        --bundle   plink_AAA https://buy.stripe.com/aaa \\
        --gift     plink_BBB https://buy.stripe.com/bbb \\
        --guild5   plink_CCC https://buy.stripe.com/ccc \\
        --guild10  plink_DDD https://buy.stripe.com/ddd \\
        --owner-price price_EEE \\
        --pack gold plink_FFF https://buy.stripe.com/fff

It edits worker/wrangler.toml, worker/src/products.js and site/index.html, then
rebuilds the translated pages. Nothing is sent anywhere: check `git diff`,
commit, and redeploy the Worker (cd worker && npx wrangler deploy).

Pack ids: group_duo, gold, battlegrounds, short_sessions, mounts_pets, explorer,
treasure, world_events.
"""
import argparse
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOML = ROOT / "worker" / "wrangler.toml"
PRODUCTS = ROOT / "worker" / "src" / "products.js"
INDEX = ROOT / "site" / "index.html"
PACKS = ["group_duo", "gold", "battlegrounds", "short_sessions", "mounts_pets", "explorer", "treasure", "world_events"]


def plink(v):
    if not re.fullmatch(r"plink_[A-Za-z0-9]+", v):
        raise SystemExit(f"{v!r} isn't a Payment Link ID (plink_...)")
    return v


def url(v):
    if not re.fullmatch(r"https://buy\.stripe\.com/[A-Za-z0-9_]+", v):
        raise SystemExit(f"{v!r} isn't a Payment Link address (https://buy.stripe.com/...)")
    return v


def toml_get(text, key):
    m = re.search(rf'^{key} = "([^"]*)"', text, re.M)
    return m.group(1) if m else None


def toml_set(text, key, value, after=None):
    line = f'{key} = "{value}"'
    if re.search(rf"^{key} = ", text, re.M):
        return re.sub(rf"^{key} = .*$", line, text, count=1, flags=re.M)
    anchor = re.search(rf"^{after} = .*$", text, re.M) if after else None
    if anchor:
        return text[:anchor.end()] + "\n" + line + text[anchor.end():]
    return text.replace("\n[[kv_namespaces]]", f"{line}\n\n[[kv_namespaces]]", 1)


def ids(text, key):
    v = toml_get(text, key) or ""
    return [x for x in v.split(",") if x.startswith("plink_")]


def site_set(text, key, value):
    new, n = re.subn(rf'(\b{key}: )"[^"]*"', rf'\1"{value}"', text, count=1)
    if not n:
        raise SystemExit(f"site/index.html: no {key} in SITE")
    return new


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("bundle", "gift", "guild5", "guild10"):
        ap.add_argument(f"--{name}", nargs=2, metavar=("PLINK", "URL"))
    ap.add_argument("--owner-price", metavar="PRICE_ID")
    ap.add_argument("--pack", nargs=3, action="append", metavar=("ID", "PLINK", "URL"), default=[])
    a = ap.parse_args()
    if not any([a.bundle, a.gift, a.guild5, a.guild10, a.owner_price, a.pack]):
        ap.print_help()
        return 1

    toml, products, index = TOML.read_text(), PRODUCTS.read_text(), INDEX.read_text()
    done = []
    if a.bundle:
        p, u = plink(a.bundle[0]), url(a.bundle[1])
        # The new $29 link first; old links stay so their purchases still count.
        toml = toml_set(toml, "PAYMENT_LINK_BUNDLE", ",".join([p] + [x for x in ids(toml, "PAYMENT_LINK_BUNDLE") if x != p]))
        index = site_set(index, "bundleUrl", u)
        index = re.sub(r'(bundleUrl: "[^"]*",)\s*//[^\n]*', rf"\1  // {p}", index, count=1)
        done.append("bundle")
    if a.gift:
        p, u = plink(a.gift[0]), url(a.gift[1])
        toml = toml_set(toml, "PAYMENT_LINK_BUNDLE", ",".join([x for x in ids(toml, "PAYMENT_LINK_BUNDLE") if x != p] + [p]))
        index = site_set(index, "giftUrl", u)
        done.append("gift")
    for n in ("guild5", "guild10"):
        v = getattr(a, n)
        if v:
            toml = toml_set(toml, f"PAYMENT_LINK_{n.upper()}", plink(v[0]))
            index = site_set(index, f"{n}Url", url(v[1]))
            done.append(n)
    if a.owner_price:
        if not re.fullmatch(r"price_[A-Za-z0-9]+", a.owner_price):
            raise SystemExit(f"{a.owner_price!r} isn't a price ID (price_...)")
        toml = toml_set(toml, "BUNDLE_OWNER_PRICE_ID", a.owner_price)
        toml = toml_set(toml, "BUNDLE_OWNER_PRICE", "$14")
        done.append("owner price")
    for pid, p, u in a.pack:
        if pid not in PACKS:
            raise SystemExit(f"unknown pack {pid!r}; use one of {', '.join(PACKS)}")
        key = f"PAYMENT_LINK_{pid.upper()}"
        toml = toml_set(toml, key, plink(p), after="PAYMENT_LINK_DUNGEONS_CLASSES")
        products, n = re.subn(rf'(\{{ id: "{pid}",[^\n]*\n[^\n]*?), sale: "soon" \}}', r"\1 }", products, count=1)
        if not n and f'id: "{pid}"' not in products:
            raise SystemExit(f"products.js: no pack {pid}")
        index, n = re.subn(rf'(\b{pid}: \{{ url: )"[^"]*"', rf'\1"{url(u)}"', index, count=1)
        if not n:
            raise SystemExit(f"site/index.html: no pack {pid} in SITE.packs")
        done.append(pid)

    TOML.write_text(toml)
    PRODUCTS.write_text(products)
    INDEX.write_text(index)
    subprocess.run([sys.executable, str(ROOT / "site-src" / "i18n" / "build.py")], check=True, stdout=subprocess.DEVNULL)
    print("Set: " + ", ".join(done))
    print("Next: check `git diff`, commit, then redeploy the Worker (cd worker && npx wrangler deploy).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
