// Boot the LOCAL web/ shell in headless chromium and prove the loader loads.
// This is the exact page Pages serves: index.html + game.js + game.png +
// worklets + (locally) game.wasm/game.pck. It exists to prove that a TRACKED
// game.js is enough for the page to find window.Engine -- the defect was that
// game.js was never in the bundle, so Engine was undefined.
import { createRequire } from 'node:module';
const require = createRequire(process.env.PROBE_REQUIRE_FROM + '/');
const { chromium } = require('playwright-core');

const url = process.env.PAGE_URL || 'http://127.0.0.1:8099/index.html';
const browser = await chromium.launch({
	executablePath: process.env.PROBE_CHROME,
	args: ['--no-sandbox', '--use-gl=swiftshader', '--enable-unsafe-swiftshader'],
});
const page = await browser.newPage({ viewport: { width: 800, height: 450 } });
const lines = [];
page.on('console', (m) => lines.push(m.type() + ': ' + m.text()));
page.on('pageerror', (e) => lines.push('pageerror: ' + e.message));
await page.goto(url, { waitUntil: 'domcontentloaded' });
const loader = await page.evaluate(() => typeof window.Engine);
let banner = false;
const start = Date.now();
while (Date.now() - start < 120000) {
	if (lines.some((l) => l.includes('Godot Engine v'))) {
		banner = true;
		break;
	}
	await page.waitForTimeout(1000);
}
const errorShown = await page.evaluate(() => {
	const el = document.getElementById('error-screen');
	const text = document.getElementById('error-text');
	return el && !el.classList.contains('hidden') ? (text ? text.textContent : '') : '';
});
console.log(JSON.stringify({ loader, banner, errorShown, logs: lines.slice(0, 25) }, null, 1));
await browser.close();
process.exit(loader === 'function' && !errorShown ? 0 : 1);
