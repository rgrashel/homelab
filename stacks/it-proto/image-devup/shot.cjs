// node shot.cjs URL PNG: opens URL in Chromium, waits for the network to go quiet, saves a screenshot, prints JSON.
const { chromium } = require("/opt/node/lib/node_modules/playwright");
(async () => {
  const [url, png] = process.argv.slice(2); const t0 = Date.now(); let out = { url };
  const browser = await chromium.launch({ args: ["--no-sandbox"] });
  try {
    const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, ignoreHTTPSErrors: true });
    const resp = await page.goto(url, { waitUntil: "networkidle", timeout: 60000 });
    await page.screenshot({ path: png, fullPage: true });
    out = { ...out, final_url: page.url(), status: resp && resp.status(), title: await page.title(), ok: true };
  } catch (e) { out = { ...out, ok: false, error: String(e.message).slice(0, 500) }; }
  await browser.close();
  console.log(JSON.stringify({ ...out, seconds: +((Date.now() - t0) / 1000).toFixed(2) }));
  process.exit(out.ok ? 0 : 1);
})();
