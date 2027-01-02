#!/usr/bin/env node
// ux_walk.mjs -- the UX lane's web instrument: walk the shipped site in a real
// browser at the two glass sizes a player actually uses and report what a
// screenshot cannot name.
//
//   npm run dev &                       # or: npm run preview
//   node scripts/web_probe/ux_walk.mjs  # frames land in ux-shots/ (gitignored)
//
// It reports, per route per viewport:
//   * console errors, uncaught page errors and failed requests (a 404 chunk is
//     the "blank page" class of defect, and it never shows in a screenshot);
//   * horizontal overflow (the page is wider than the glass);
//   * clipped text (a box whose own text does not fit: scrollWidth/Height over
//     clientWidth/Height while overflow is hidden or clipped);
//   * an interactive control with no accessible name (an icon-only button);
//   * a control that is focusable but has no box.
// Exit 0 = nothing reported. Exit 1 = at least one finding.
//
// The Godot client is audited by game/tests/probe_ui_screens.gd (a display, a
// real theme). This one is the BROWSER surface: the site, the codex, the admin
// gate. Same rule as the probe: it renders, so it is a receipt a human runs,
// not a headless CI gate.
import { chromium } from 'playwright';
import { mkdirSync } from 'node:fs';

const BASE = process.env.UX_BASE || 'http://127.0.0.1:3000';
const OUT = process.env.UX_SHOTS || 'ux-shots';

const ROUTES = [
  ['home', '/'],
  ['play', '/play'],
  ['codex', '/codex'],
  ['codex-graph', '/codex/graph'],
  ['lore', '/lore'],
  ['experiences', '/experiences'],
  ['agents', '/agents'],
  ['accessibility', '/accessibility'],
  ['admin', '/admin'],
];

const VIEWPORTS = [
  { w: 1280, h: 720 },
  { w: 800, h: 450 },
];

const findings = [];
const note = (route, glass, kind, detail) => {
  const line = `${kind}  ${route} ${glass}  ${detail}`;
  findings.push(line);
  console.log(`  FINDING ${line}`);
};

// The in-page audit. Runs after the page settles; returns one row per finding.
function audit() {
  const out = [];
  const describe = (el) => {
    const id = el.id ? `#${el.id}` : '';
    const cls = (el.className && typeof el.className === 'string')
      ? '.' + el.className.trim().split(/\s+/).slice(0, 3).join('.')
      : '';
    const text = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 60);
    return `${el.tagName.toLowerCase()}${id}${cls} "${text}"`;
  };

  // 1. Horizontal overflow: the document is wider than the glass.
  const docW = document.documentElement.scrollWidth;
  if (docW > window.innerWidth + 1) {
    const wide = [];
    for (const el of document.querySelectorAll('body *')) {
      const r = el.getBoundingClientRect();
      if (r.width === 0) continue;
      if (r.right > window.innerWidth + 1) wide.push(`${describe(el)} right=${Math.round(r.right)}`);
      if (wide.length >= 6) break;
    }
    out.push({ kind: 'overflow-x', detail: `document ${docW}px > glass ${window.innerWidth}px :: ${wide.join(' | ')}` });
  }

  // 2. Clipped text: a box that cuts its own sentence.
  for (const el of document.querySelectorAll('body *')) {
    if (el.children.length > 0 && !el.matches('button, a, span, p, h1, h2, h3, h4, li, td, th, label')) continue;
    const own = Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent.trim());
    if (!own) continue;
    const cs = getComputedStyle(el);
    const clipsX = cs.overflowX === 'hidden' || cs.overflowX === 'clip';
    const clipsY = cs.overflowY === 'hidden' || cs.overflowY === 'clip';
    const r = el.getBoundingClientRect();
    // A visually-hidden element (sr-only / a focus-only skip link) is a 1-2px
    // box ON PURPOSE: its text is for a screen reader, not a clipped sentence.
    if (r.width <= 2 || r.height <= 2) continue;
    const cutX = clipsX && el.scrollWidth > el.clientWidth + 1;
    const cutY = clipsY && el.scrollHeight > el.clientHeight + 1;
    if (cutX || cutY) {
      out.push({
        kind: 'clipped-text',
        detail: `${describe(el)} box=${Math.round(r.width)}x${Math.round(r.height)} content=${el.scrollWidth}x${el.scrollHeight}`,
      });
    }
  }

  // 3. A control with no accessible name.
  for (const el of document.querySelectorAll('button, a[href], [role="button"], input:not([type="hidden"]), select, textarea')) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const text = (el.innerText || el.textContent || '').trim();
    const name = text
      || el.getAttribute('aria-label')
      || el.getAttribute('title')
      || (el.getAttribute('aria-labelledby') ? document.getElementById(el.getAttribute('aria-labelledby'))?.textContent : '')
      || (el.querySelector('img[alt]')?.getAttribute('alt') || '')
      || (el.tagName === 'INPUT' ? (el.getAttribute('placeholder') || '') : '');
    if (!String(name || '').trim()) out.push({ kind: 'bare-control', detail: describe(el) });
  }

  // 4. A focusable control with no box (a stop a keyboard user lands on and
  //    cannot see).
  for (const el of document.querySelectorAll('a[href], button, [tabindex]')) {
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    const hidden = cs.visibility === 'hidden' || cs.display === 'none';
    if (!hidden && (r.width === 0 || r.height === 0)) {
      out.push({ kind: 'zero-size-control', detail: describe(el) });
    }
  }

  return out;
}

async function walk() {
  mkdirSync(OUT, { recursive: true });
  const browser = await chromium.launch();
  for (const glass of VIEWPORTS) {
    const glassName = `${glass.w}x${glass.h}`;
    const context = await browser.newContext({ viewport: { width: glass.w, height: glass.h } });
    // The gate reads sessionStorage after mount, so seeding it before the page
    // script runs is the whole unlock. Only do it when the dev server was
    // started with the matching VITE_*_SHA; otherwise the gate stays up and the
    // walk measures the wall instead of the room behind it.
    if (process.env.UX_GATE_SESSION) {
      await context.addInitScript(([key]) => {
        try { window.sessionStorage.setItem(key, '1'); } catch { /* private mode */ }
      }, [process.env.UX_GATE_SESSION]);
    }
    for (const [slug, route] of ROUTES) {
      const page = await context.newPage();
      const errors = [];
      page.on('console', (m) => {
        if (m.type() === 'error') errors.push(`console: ${m.text().slice(0, 200)}`);
      });
      page.on('pageerror', (e) => errors.push(`pageerror: ${String(e.message).slice(0, 200)}`));
      page.on('requestfailed', (r) => errors.push(`requestfailed: ${r.url().slice(0, 120)} ${r.failure()?.errorText || ''}`));
      page.on('response', (r) => {
        if (r.status() >= 400) errors.push(`http ${r.status()}: ${r.url().slice(0, 120)}`);
      });
      try {
        await page.goto(BASE + route, { waitUntil: 'networkidle', timeout: 45000 });
      } catch (e) {
        errors.push(`navigation: ${String(e.message).slice(0, 160)}`);
      }
      await page.waitForTimeout(600);
      await page.screenshot({ path: `${OUT}/${slug}-${glassName}.png`, fullPage: false });
      const rows = await page.evaluate(audit);
      if (process.env.UX_CLICK_PROBE) {
        const dead = await page.evaluate(async () => {
          const dead = [];
          const buttons = Array.from(document.querySelectorAll('main button, [role="button"]'))
            .filter((b) => !b.disabled && b.getBoundingClientRect().width > 0);
          for (const b of buttons) {
            const before = document.body.innerHTML.length + '|' + location.href;
            b.click();
            await new Promise((r) => setTimeout(r, 250));
            const after = document.body.innerHTML.length + '|' + location.href;
            if (before === after) {
              dead.push((b.innerText || b.getAttribute('aria-label') || b.className || b.tagName)
                .replace(/\s+/g, ' ').trim().slice(0, 60));
            }
          }
          return dead;
        });
        for (const d of dead) rows.push({ kind: 'dead-button', detail: `"${d}"` });
      }
      const h1s = await page.evaluate(() => document.querySelectorAll('h1').length);
      console.log(`  ${slug} ${glassName}  rows=${rows.length} errors=${errors.length} h1=${h1s}`);
      for (const e of errors) note(slug, glassName, 'console', e);
      for (const row of rows) note(slug, glassName, row.kind, row.detail);
      await page.close();
    }
    await context.close();
  }
  await browser.close();
}

await walk();
console.log(`\n=== UX WALK FINDINGS (${findings.length}) ===`);
for (const f of findings) console.log(f);
process.exit(findings.length === 0 ? 0 : 1);
