"""Headless browsing for the lab lead (homelab tools/browser). Usage inside the container:
  browse.py shot URL OUT.png [--dark] [--width W --height H] [--full]   screenshot a page (after it settles)
  browse.py text URL                                                    print the page's title, final URL and visible text
  browse.py click URL SELECTOR                                          open URL, click SELECTOR, report where it ends up
  browse.py script FILE.py                                              run a Playwright script; it gets `page` and `browser`
A fresh browser profile each run (no cookies kept). Output files go under /out (tasmania: the folder given to browse)."""
import sys, re, runpy, argparse
from playwright.sync_api import sync_playwright

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd"); ap.add_argument("args", nargs="*")
    ap.add_argument("--dark", action="store_true"); ap.add_argument("--full", action="store_true")
    ap.add_argument("--width", type=int, default=1280); ap.add_argument("--height", type=int, default=900)
    a = ap.parse_args()
    with sync_playwright() as p:
        b = p.chromium.launch()
        ctx = b.new_context(viewport={"width": a.width, "height": a.height}, color_scheme="dark" if a.dark else "light")
        page = ctx.new_page()
        if a.cmd == "shot":
            url, out = a.args
            page.goto(url, wait_until="networkidle", timeout=45000)
            page.screenshot(path=out, full_page=a.full); print(f"saved {out} ({page.title()!r}, {page.url})")
        elif a.cmd == "text":
            page.goto(a.args[0], wait_until="networkidle", timeout=45000)
            print("title:", page.title()); print("url:", re.sub(r"token=[^&]+", "token=<redacted>", page.url))
            print(page.inner_text("body")[:4000])
        elif a.cmd == "click":
            url, sel = a.args
            page.goto(url, wait_until="networkidle", timeout=45000); page.click(sel)
            page.wait_for_load_state("networkidle", timeout=45000)
            print("ended at:", re.sub(r"token=[^&]+", "token=<redacted>", page.url), "| title:", page.title())
            print(re.sub(r"\s+", " ", page.inner_text("body"))[:300])
        elif a.cmd == "script":
            runpy.run_path(a.args[0], init_globals={"page": page, "browser": b, "context": ctx})
        else:
            sys.exit(__doc__)
        b.close()

main()
