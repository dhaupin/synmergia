import { chromium } from 'playwright';
const url = process.argv[2] || 'https://synmergia.pages.dev/';
const b = await chromium.launch({ executablePath: '/usr/bin/chromium', args: ['--no-sandbox','--use-gl=swiftshader','--enable-unsafe-swiftshader'] });
const page = await b.newPage({ viewport: { width: 1280, height: 720 } });
const logs = [];
page.on('console', m => logs.push(m.type()+': '+m.text().slice(0,160)));
page.on('pageerror', e => logs.push('pageerror: '+String(e).slice(0,160)));
await page.goto(url, { waitUntil: 'load', timeout: 90000 });
await page.waitForTimeout(60000);
const info = await page.evaluate(() => ({
  hasEngine: typeof window.Engine,
  hasAgent: typeof window.__synAgent,
  hasResult: typeof window.__synAgentResult,
  canvas: (() => { const c=document.querySelector('canvas'); return c ? {w:c.width,h:c.height,cw:c.clientWidth,ch:c.clientHeight} : null; })(),
  title: document.title,
  bodyText: (document.body.innerText||'').slice(0,300),
}));
console.log(JSON.stringify(info, null, 1));
console.log('--- console ---'); console.log(logs.slice(-25).join('\n'));
await page.screenshot({ path: '/tmp/live.png' });
await b.close();
