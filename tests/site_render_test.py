"""The website as a visitor sees it (website redesign, final review findings).

Loads pages in headless Chrome and checks what static checks can't: the top
bar's Download is gold everywhere, its links wrap instead of hiding off the
edge on phones, the keyboard focus ring isn't clipped, and shared pieces
(footer colour, status colours, the try page's step tag) look the same on
every page. Skipped when playwright or Chrome isn't installed.

    python3 tests/site_render_test.py
"""
import functools
import http.server
import pathlib
import socketserver
import sys
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
CHROME = "/usr/bin/google-chrome"
FULL = ["index.html", "install.html", "calculator.html", "try.html", "vote.html", "community.html", "privacy.html",
        "studio/", "bug/", "roadmap/", "features/", "guides/", "help/", "changelog/", "patch/", "translate/",
        "de/index.html", "ru/index.html", "fr/install.html"]


def serve():
    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a):
            pass
    handler = functools.partial(Quiet, directory=str(SITE))
    httpd = socketserver.TCPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd, f"http://127.0.0.1:{httpd.server_address[1]}/"


def main():
    try:
        from playwright.sync_api import sync_playwright
    except ImportError:
        print("skipped: playwright not installed"); return 0
    if not pathlib.Path(CHROME).exists():
        print("skipped: no Chrome"); return 0
    httpd, base = serve()
    problems = []
    with sync_playwright() as p:
        b = p.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])

        def page(path, width):
            pg = b.new_page(viewport={"width": width, "height": 800})
            pg.route("**/*", lambda r: r.continue_() if r.request.url.startswith(base) else r.abort())
            pg.goto(base + path)
            pg.wait_for_timeout(150)
            return pg

        footer_colours = {}
        for path in FULL:
            for width in (1280, 360):
                pg = page(path, width)
                # The Download in the top bar is the gold button on every page.
                bg = pg.evaluate("getComputedStyle(document.querySelector('.topbar .btn-primary')).backgroundImage")
                if "gradient" not in bg:
                    problems.append(f"{path} @{width}: the top bar's Download isn't gold")
                # Every top bar link is on screen: the row wraps instead of hiding links off the edge.
                hidden = pg.evaluate("""() => [...document.querySelectorAll('.topbar nav a')].filter(a => {
                    const r = a.getBoundingClientRect(); return r.right > innerWidth + 0.5 || r.left < -0.5; }).map(a => a.textContent)""")
                if hidden:
                    problems.append(f"{path} @{width}: top bar links off screen: {', '.join(hidden)}")
                # The focus ring around a top bar link isn't clipped by its row.
                clipped = pg.evaluate("""() => { const n = document.querySelector('.topbar nav'); const cs = getComputedStyle(n);
                    return cs.overflowX !== 'visible' || cs.overflowY !== 'visible'; }""")
                if clipped:
                    problems.append(f"{path} @{width}: the top bar's link row clips the focus ring")
                if width == 1280:
                    footer_colours[path] = pg.evaluate("getComputedStyle(document.querySelector('footer.site p')).color")
                    discord = pg.evaluate("!!document.querySelector('footer.site a[href*=\"discord.gg\"]')")
                    if not discord:
                        problems.append(f"{path}: the footer has no Discord link")
                pg.close()
        if len(set(footer_colours.values())) > 1:
            problems.append("the footer text colour differs between pages: " + ", ".join(f"{k}={v}" for k, v in footer_colours.items()))

        # The try page's step tag is plain coloured text, as in the game.
        pg = page("try.html", 1280)
        border = pg.evaluate("getComputedStyle(document.getElementById('t-tag')).borderTopWidth")
        if border not in ("0px", ""):
            problems.append(f"try.html: the tracker's step tag has a border ({border})")
        pg.close()

        # Status colours still show on cards that set --c (patch check, changelog).
        for path, sel in (("patch/", ".check"), ("changelog/", ".ver.filled")):
            pg = page(path, 1280)
            colours = pg.evaluate(f"""() => [...document.querySelectorAll('{sel}')].map(e => {{
                const want = getComputedStyle(e).getPropertyValue('--c').trim(); return [want, getComputedStyle(e).borderTopColor]; }})""")
            line = pg.evaluate("getComputedStyle(document.body).getPropertyValue('--line').trim()")
            coloured = [c for c in colours if c[0] and c[0] != line and c[0] != "var(--line)"]
            if coloured:
                probe = pg.evaluate(f"""() => {{ const e = document.createElement('div'); e.style.color = getComputedStyle(document.querySelector('{sel}')).getPropertyValue('--c'); document.body.appendChild(e); return getComputedStyle(e).color; }}""")
                first = coloured[0]
                el_border = colours[[c[0] for c in colours].index(first[0])][1]
                if probe != el_border:
                    problems.append(f"{path}: cards don't show their status colour (border {el_border}, wanted {probe})")
            pg.close()
            # No cut corners left.
        pg = page("changelog/", 1280)
        cut = pg.evaluate("[...document.querySelectorAll('.chip')].some(c => getComputedStyle(c).clipPath !== 'none')")
        if cut:
            problems.append("changelog/: the jump chips still have cut corners")
        pg.close()
        b.close()
    httpd.shutdown()
    for p_ in problems:
        print("FAIL " + p_)
    print(f"{len(FULL)} pages rendered, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
