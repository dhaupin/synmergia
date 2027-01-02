import { chromium } from 'playwright';

const URL = process.argv[2] || 'https://staging.synmergia.pages.dev/game/';
const b = await chromium.launch({
  executablePath: '/usr/bin/chromium',
  args: ['--no-sandbox', '--use-gl=swiftshader', '--enable-unsafe-swiftshader'],
});
const page = await b.newPage({ viewport: { width: 1280, height: 720 } });
const rows = [];
page.on('console', (m) => {
  const t = m.text();
  if (!t.includes('[A11Y]')) return;
  try {
    rows.push(JSON.parse(t.slice(t.indexOf('{'))));
  } catch (e) {}
});
await page.goto(URL, { waitUntil: 'load', timeout: 90000 });
await page.waitForTimeout(45000);
const canvas = await page.evaluate(() => {
  const c = document.querySelector('canvas');
  return c ? { w: c.width, h: c.height } : null;
});
console.log('canvas ' + JSON.stringify(canvas));

function find(kw) {
  const k = kw.toLowerCase();
  for (let i = rows.length - 1; i >= 0; i--) {
    const r = rows[i];
    const hay = (String(r.action || '') + ' ' + String(r.id || '')).toLowerCase();
    if (hay.includes(k) && r.rect) return r;
  }
  return null;
}

async function clickLabel(kw, label) {
  const r = find(kw);
  if (!r) {
    console.log('MISS ' + label);
    return false;
  }
  await page.mouse.click(r.rect.x + r.rect.w / 2, r.rect.y + r.rect.h / 2);
  await page.waitForTimeout(3500);
  console.log('CLICK ' + label + ' ' + JSON.stringify(r.rect));
  return true;
}

const steps = [
  ['start playing', 'Start playing'],
  ['continue offline', 'Continue offline'],
  ['create new', 'Create New'],
  ['human', 'Human'],
  ['warrior', 'Warrior'],
  ['enter world', 'Enter World'],
];
for (const [kw, label] of steps) {
  await clickLabel(kw, label);
}

await page.keyboard.press('j');
await page.waitForTimeout(4000);
await page.screenshot({ path: '/tmp/live_journal.png' });
const quest = rows.filter((r) => String(r.id || '').toLowerCase().includes('questui/panel') && r.rect && r.rect.w > 300);
console.log('quest-rows ' + quest.length);
for (const r of quest.slice(-6)) {
  console.log('ROW ' + JSON.stringify({ id: r.id, action: r.action, rect: r.rect }));
}
await b.close();
