import {chromium} from 'playwright';
import {serve} from './server.mjs';
const {server, url} = await serve();
const browser = await chromium.launch({headless: true, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist']});
try {
  const page = await browser.newPage({viewport: {width: 1920, height: 1080}});
  await page.goto(url, {waitUntil: 'networkidle'});
  await page.evaluate(() => window.__filmReady);
  for (const t of [35, 39.5, 42.3]) {
    await page.evaluate(x => window.seek(x), t);
    const r = await page.evaluate(() => {
      const b = document.querySelector('section[data-shot="offline"] .offline-device-wrap').getBoundingClientRect();
      const badge = document.querySelector('section[data-shot="offline"] .local-badge').getBoundingClientRect();
      return {wrap: [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)], badge: [Math.round(badge.y), Math.round(badge.bottom)]};
    });
    console.log(t, JSON.stringify(r));
  }
} finally { await browser.close(); server.close(); }
