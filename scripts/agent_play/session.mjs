#!/usr/bin/env node
// The persistent play session: one chromium, one wasm game, served as JSON on
// localhost so any number of short `play` commands share it.
//
// Why a session at all: booting the wasm build costs ~40 s (software GL), so a
// one-shot CLI would spend the whole budget on startup and lose the world state
// between commands. An agent plays in many small steps; the session keeps the
// game alive between them.
//
// The wire is the SAME primitives the native door speaks
// (observe/act/wait_for/events) because the in-page bridge forwards to the same
// AgentDriver. `read` is the a11y view of that one tree, so a screen reader and
// an agent are reading the same nodes.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const STATE_PATH = path.join(os.tmpdir(), 'syn_agent_play.json');

const argv = process.argv.slice(2);
const flag = (name, dflt) => {
	const i = argv.indexOf('--' + name);
	return i >= 0 && argv[i + 1] ? argv[i + 1] : dflt;
};
const has = (name) => argv.includes('--' + name);

const TARGET = flag('target', 'local');
// The shipped client lives under /game/ (the site root is the marketing page).
// A default of the bare origin navigated to the marketing index.html, which has
// no Godot and no agent surface, so `--target live` sat out its whole boot
// budget and reported "window.SynmergiaAgent never appeared" with an empty
// console -- a wrong URL, not a dead client.
const LIVE_URL = flag('url', 'https://synmergia.creadev.org/game');
const PORT = parseInt(flag('port', '8137'), 10);
const HEADED = has('headed');
// The eyes, from outside, when the door itself is blind: eyestruct borrows
// this browser through its DevTools port (opt-in; it opens a local port).
const CDP_PORT = Number(flag('cdp-port', process.env.PROBE_CDP_PORT || '0')) || 0;
const IDLE_MS = parseInt(flag('idle-minutes', '60'), 10) * 60000;
// A boot that never publishes the agent surface leaves no reason behind: the
// page's own console is drained (a per-frame print would be a disk bomb). With
// --console-log the rig keeps the FIRST `--console-max` lines and every page
// error, so a dead boot says why instead of only "never appeared".
const CONSOLE_LOG = flag('console-log', null);
const CONSOLE_MAX = parseInt(flag('console-max', '2000'), 10);
// A 38 MB wasm on software GL can take longer than the old fixed 180 s.
const BOOT_SECONDS = parseInt(flag('boot-seconds', '180'), 10);
let consoleLines = 0;

function logConsole(kind, text) {
	if (!CONSOLE_LOG || consoleLines >= CONSOLE_MAX) return;
	// Per-tick and per-frame GL chatter is not evidence: two lines per tick fill
	// the whole budget in seconds and push the one error that matters out of it.
	if (/TickService|GL Driver Message/.test(text)) return;
	consoleLines += 1;
	try { fs.appendFileSync(CONSOLE_LOG, `[${kind}] ${text}\n`); } catch { /* best effort */ }
}

// playwright-core lives in scripts/web_probe (the probe rig installs it);
// resolve from there so a play session needs no second install.
function loadPlaywright() {
	const require = createRequire(import.meta.url);
	for (const base of [HERE, path.join(ROOT, 'scripts', 'web_probe')]) {
		try {
			return require(require.resolve('playwright-core', { paths: [base] }));
		} catch { /* next candidate */ }
	}
	console.error('[session] playwright-core not found. Run: npm install --prefix scripts/web_probe');
	process.exit(2);
}

const MIME = {
	'.html': 'text/html; charset=utf-8',
	'.js': 'text/javascript; charset=utf-8',
	'.mjs': 'text/javascript; charset=utf-8',
	'.wasm': 'application/wasm',
	'.pck': 'application/octet-stream',
	'.png': 'image/png',
	'.json': 'application/json',
	'.css': 'text/css; charset=utf-8',
	'.svg': 'image/svg+xml',
};

// The threaded Godot build only boots when the page is cross-origin isolated,
// so the local server sends the same headers scripts/serve_web.py sends.
function staticServer(dir) {
	return http.createServer((req, res) => {
		const url = decodeURIComponent((req.url || '/').split('?')[0]);
		const rel = url === '/' ? '/index.html' : url;
		const file = path.join(dir, path.normalize(rel).replace(/^(\.\.[/\\])+/, ''));
		fs.readFile(file, (err, buf) => {
			if (err) { res.writeHead(404); res.end('not found'); return; }
			res.writeHead(200, {
				'Content-Type': MIME[path.extname(file)] || 'application/octet-stream',
				'Cross-Origin-Opener-Policy': 'same-origin',
				'Cross-Origin-Embedder-Policy': 'require-corp',
				'Cross-Origin-Resource-Policy': 'cross-origin',
				'Cache-Control': 'no-cache',
			});
			res.end(buf);
		});
	});
}

let browser = null;
let page = null;
let staticSrv = null;
// The a11y stream is the only place a control's RECT is published (observe()
// carries stable handles, not geometry). Keep the last rect per handle so a
// `click` can be a REAL pointer press: activation by handle emits `pressed`
// directly, which cannot reproduce a defect that lives in GUI input.
const a11yRects = new Map();

function rememberRect(line) {
	if (!String(line).startsWith('[A11Y] ')) return;
	try {
		const row = JSON.parse(String(line).slice(7));
		if (row && row.id && row.rect) a11yRects.set(String(row.id), row.rect);
	} catch { /* not a row */ }
}
let bootedAt = Date.now();
let lastTouch = Date.now();

// ---------------------------------------------------------------- reading ---
// One vocabulary for both audiences: the role a screen reader announces and
// the role an agent reasons about are the same word.
function roleOf(entry) {
	const kind = String(entry.kind || '').toLowerCase();
	if (kind.includes('button')) return 'button';
	if (kind.includes('edit') || kind.includes('field') || kind.includes('text')) return 'edit';
	if (kind === 'entity') return 'world';
	return kind || 'control';
}

function reading(snap) {
	const lines = [];
	for (const a of snap.actions || []) {
		const bits = [];
		if (a.focused) bits.push('focused');
		if (a.disabled) bits.push('unavailable');
		if (a.value !== undefined && a.value !== null && a.value !== '') {
			bits.push('value "' + (a.value === '<set>' ? '(set)' : a.value) + '"');
		}
		const detail = a.detail ? ' - ' + a.detail : '';
		lines.push(`${roleOf(a)} "${a.action}"${detail}${bits.length ? ' [' + bits.join(', ') + ']' : ''}`);
	}
	return lines;
}

// ------------------------------------------------------------ label match ---
// Agents and screen-reader users speak LABELS ("Enter World"), not engine
// handles. Resolve to the stable handle, and refuse to guess when ambiguous.
function resolve(snap, needle) {
	const actions = (snap.actions || []).filter((a) => !a.disabled);
	const exact = actions.filter((a) => String(a.action) === needle);
	if (exact.length === 1) return { hit: exact[0] };
	if (exact.length > 1) return { ambiguous: exact };
	const lower = String(needle).toLowerCase();
	const ci = actions.filter((a) => String(a.action).toLowerCase() === lower);
	if (ci.length === 1) return { hit: ci[0] };
	if (ci.length > 1) return { ambiguous: ci };
	const sub = actions.filter((a) => String(a.action).toLowerCase().includes(lower));
	if (sub.length === 1) return { hit: sub[0] };
	if (sub.length > 1) return { ambiguous: sub };
	return { missing: true };
}

// ------------------------------------------------------------------ verbs ---
// The wasm boundary hands back a JSON STRING (the host publishes each hook's
// result on window.__synAgentResult; a create_callback return does not survive
// the JS/GDScript boundary). Parse it here so every consumer sees an object.
const asObj = (v) => {
	if (v && typeof v === 'object') return v;
	try { return JSON.parse(v); } catch (e) { return { ok: false, reason: 'unparseable reply: ' + String(v).slice(0, 160) }; }
};

async function observe() {
	return asObj(await page.evaluate(() => window.SynmergiaAgent.observe()));
}

async function act(id, args) {
	return asObj(await page.evaluate(([i, a]) => window.SynmergiaAgent.act(i, a), [id, args || {}]));
}

async function events(since) {
	return asObj(await page.evaluate((s) => window.SynmergiaAgent.events(s), since));
}

// The eyes. The door IS the camera (the frame a screen reader's user is looking
// at), so the rig asks the door and never invents a capture of its own. When the
// door is blind - no `see` hook, or an honest refusal naming no renderer - the
// family adapter (eyestruct, over this browser's DevTools port) is the one
// fallback, and the descriptor says which lane took the frame.
async function shot(opts = {}) {
	const label = opts.label || 'play';
	const out = opts.out || path.join(os.tmpdir(), 'syn_play.png');
	let door;
	try {
		door = asObj(await page.evaluate((o) => window.SynmergiaAgent.see(o), { label, inline: true }));
	} catch (e) {
		door = { ok: false, reason: 'the door has no see hook: ' + (e && e.message ? e.message : String(e)) };
	}
	if (door.ok && door.base64) {
		fs.writeFileSync(out, Buffer.from(door.base64, 'base64'));
		return { ok: true, mode: door.mode || 'image', provider: door.provider || 'engine', path: out, bytes: door.bytes, width: door.width, height: door.height, frame: door.frame, note: 'the door captured this frame' };
	}
	if (!CDP_PORT) return { ...door, reason: String(door.reason || 'the door has no eyes') + ' (no --cdp-port for the adapter fallback)' };
	const { createSeeAdapter, eyestructSpot } = await import('gamestruct/adapters/eyestruct');
	const bin = process.env.EYESTRUCT_BIN || path.join(ROOT, 'scripts/web_probe/node_modules/.bin/eyestruct');
	const see = createSeeAdapter({ spot: eyestructSpot({ bin, cwd: ROOT }), cwd: ROOT, viewport: '1280x720' });
	const res = await see({ label, session: 'http://127.0.0.1:' + CDP_PORT });
	if (!res.ok) return res;
	try { fs.copyFileSync(path.resolve(ROOT, res.path), out); } catch (e) { return { ok: false, reason: 'the adapter frame could not be copied: ' + e.message }; }
	return { ...res, path: out, door: door.reason };
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Walk a body into reach of its target WITHOUT inventing a sensor: the game
// already answers the distance in its own refusal (`target 'X' is 48.4 m away
// (reach 3.0 m)`), so the rig reads that number instead of guessing from the
// frame rate. Each burst holds one direction, halts, and asks again; a burst
// that does not close reverses the direction once, because `forward` is
// relative to the body's facing and round 82 measured it walking away.
//
// It stops the moment the cast is ACCEPTED (a hit landed) or the distance is
// inside `reach`, and it refuses by name when the refusal is about something
// else (a wrong slot, a cooldown, no mana) -- a walk that cannot start must
// not look like a walk that is slow.
//
// ROUND 97: it STEERS. A hold of `forward` only closes a gap that is dead
// ahead; measured on the live client, 14 bursts of `forward` toward a target
// 45 deg off the facing moved the gap 24.3 m -> 24.3 m, because the old loop
// only reversed after the gap GREW twice and a perpendicular walk neither
// grows nor closes. The door now answers `player.facing_deg` and
// `target.bearing_deg` (the body's own `facing_yaw`), so one subtraction is the
// whole homing law. The pure form below is exported so a rig self-test can pin
// it without a browser.
function wrapDeg(d) {
	let x = Number(d) % 360;
	if (x > 180) x -= 360;
	if (x <= -180) x += 360;
	return x;
}

// The `look` argument that turns the body onto its target, in MILLIRADIANS
// (the wire's unit), or null when the wire does not answer a bearing.
export function steerYawMilli(facingDeg, bearingDeg) {
	const f = Number(facingDeg);
	const b = Number(bearingDeg);
	if (!Number.isFinite(f) || !Number.isFinite(b)) return null;
	return wrapDeg(b - f) * Math.PI / 180 * 1000;
}

// The rig's STALL LAW, as pure numbers so the next reader can check it:
//   a sample is FLAT when the gap moved less than STALL_FLAT_M since the last
//   one; this many flat samples in a row is a STALL; a stall turns the body by
//   STALL_DETOUR_DEG to one side (alternating), holds for STALL_DETOUR_MS, then
//   the loop re-aims and walks again -- at most STALL_MAX_ATTEMPTS times.
// Round 98 measured why it is needed: a steered hold into a 12 m wall stops dead
// (12 m -> 7.25 m, then 20 flat samples) and only a side-step goes round it.
export const STALL_FLAT_M = 0.05;
export const STALL_SAMPLES = 2;
export const STALL_DETOUR_DEG = 55;
export const STALL_DETOUR_MS = 700;
export const STALL_MAX_ATTEMPTS = 6;

// Which way to step on attempt N (1-based): one side, then the other.
export function stallSide(attempt) {
	return Number(attempt) % 2 === 1 ? 1 : -1;
}

async function approach(cmd) {
	// The door's attack verb takes a ZERO-BASED skillbar slot (`use_skill(slot)`,
	// and `_skill_reach` indexes `skillbar[slot]`). The band's first slot is the
	// class kit's first skill, so 0 is a hero's own strike.
	const slot = Math.max(0, Number(cmd.slot) || 0);
	const reach = Number(cmd.reach) > 0 ? Number(cmd.reach) : 2.5;
	const end = Date.now() + (Number(cmd.timeout_ms) || 90000);
	let s = await observe();
	let target = s.target ? String(s.target.name || s.target.id) : null;
	// A body must be SELECTED before the attack verb judges a distance at all.
	// The handle door does that: measured 2026-12-12, `act('world:entity_40')`
	// selects the dummy even though it answers "the verb did nothing" (the
	// world handle's own action is inspect, and inspecting selects). A pointer
	// press is the fallback, because a press at a world body's published rect
	// selected the body under that pixel (the guard), not the body named.
	if (!target) {
		let id = cmd.id;
		if (!id) {
			const r = resolve(s, cmd.label);
			if (r.ambiguous) return { ok: false, reason: `ambiguous label "${cmd.label}"`, candidates: r.ambiguous.map((a) => a.action) };
			if (r.missing) return { ok: false, reason: `no action labelled "${cmd.label}"` };
			id = r.hit.id;
		}
		await act(id, {});
		await sleep(500);
		s = await observe();
		target = s.target ? String(s.target.name || s.target.id) : null;
		if (!target) {
			const rect = a11yRects.get(id);
			if (rect) {
				await page.mouse.click(rect.x + rect.w / 2, rect.y + rect.h / 2, { button: 'right' });
				await sleep(600);
				s = await observe();
				target = s.target ? String(s.target.name || s.target.id) : null;
			}
		}
		if (!target) return { ok: false, reason: `nothing was selected by ${id}` };
	}
	const trail = [];
	const turns = [];
	let dist = null;
	let prev = null;
	let grew = 0;
	let flips = 0;
	let bursts = 0;
	let holding = false;
	// The stall law's own state (see the constants above).
	let flat = 0;
	let stalls = 0;
	let lastSample = null;
	// HOLD the key between samples. Measured 2026-12-12 on the wasm client:
	// the page draws 0.3-0.5 frames per second, and Godot clamps one physics
	// delta, so a 500 ms burst is ONE frame and moves ~0.3 m while the body
	// reports `moving`. The old loop halted every 750 ms, so the gap closed
	// ~0.15 m per probe and the "did not close" test fired on that noise,
	// turning a walk that was working into a walk that looked lost. A hold of
	// 1.5 s, and a flip only when the gap opens twice in a row, is the same
	// law at the frame rate this client actually delivers.
	while (Date.now() < end) {
		const cast = await act('attack', { skill: slot });
		if (cast.ok === true) {
			// Accepted by the SAME reach the cast asks, so this is a cast that
			// happened, not a swing logged at 100 m (round 59's defect).
			if (holding) await act('stop');
			return { ok: true, landed: true, distance: dist === null ? null : +dist.toFixed(2), trail, turns, bursts, stalls, target, cast };
		}
		const reason = String(cast.reason || '');
		// The refusal carries the number (`distance_m`), so read the field and
		// only fall back to the words for a refusal that predates it.
		const from_field = Number(cast.distance_m);
		const m = reason.match(/([\d.]+)\s*m away/);
		if (!Number.isFinite(from_field) && !m) {
			// A cooldown is not a distance refusal: wait it out, do not walk.
			if (/cool|cooldown/i.test(reason)) { await sleep(700); continue; }
			if (holding) await act('stop');
			return { ok: false, reason: 'the attack refused for another reason: ' + reason, trail, target };
		}
		dist = Number.isFinite(from_field) ? from_field : parseFloat(m[1]);
		trail.push(+dist.toFixed(2));
		if (dist <= reach) {
			if (holding) await act('stop');
			return { ok: true, in_reach: true, landed: false, distance: +dist.toFixed(2), trail, turns, bursts, stalls, target, cast };
		}
		// --- the stall detector -------------------------------------------
		flat = lastSample !== null && Math.abs(dist - lastSample) < STALL_FLAT_M ? flat + 1 : 0;
		lastSample = dist;
		if (flat >= STALL_SAMPLES && stalls < STALL_MAX_ATTEMPTS) {
			// A held forward key that is not closing is a blocker. Step round it:
			// one bounded turn, one short hold, then the loop re-aims at the mark.
			stalls += 1;
			flat = 0;
			const navStall = await observe();
			const bearingStall = navStall && navStall.target ? Number(navStall.target.bearing_deg) : null;
			if (Number.isFinite(bearingStall)) {
				const detour = (bearingStall + STALL_DETOUR_DEG * stallSide(stalls)) * Math.PI / 180 * 1000;
				if (holding) { await act('stop'); holding = false; }
				await act('look', { yaw: detour, pitch: 0 });
				await act('move', { forward: 1 });
				holding = true;
				await sleep(STALL_DETOUR_MS);
				turns.push({ stall: stalls, side: stallSide(stalls), detour_deg: STALL_DETOUR_DEG });
				bursts += 1;
				continue;
			}
		}
		grew = prev !== null && dist > prev + 0.25 ? grew + 1 : 0;
		if (grew >= 2 && flips < 2) {
			if (holding) { await act('stop'); holding = false; }
			await act('look', { yaw: 180 * Math.PI / 180 * 1000, pitch: 0 });
			flips += 1;
			grew = 0;
		}
		prev = dist;
		// Face the target, then hold. A fresh observation is what carries the
		// two angles (the refusal carries only the distance), and it costs one
		// door call per 1.5 s burst. When the wire answers no bearing (an older
		// build) the old reversal law still runs, so the loop degrades instead
		// of walking blind.
		const nav = await observe();
		const turn = steerYawMilli(nav && nav.player ? nav.player.facing_deg : null,
			nav && nav.target ? nav.target.bearing_deg : null);
		if (turn !== null) {
			if (Math.abs(turn) > 5) await act('look', { yaw: turn, pitch: 0 });
			turns.push(Math.round(turn / 1000 * 180 / Math.PI * 10) / 10);
		}
		if (!holding) { await act('move', { forward: 1 }); holding = true; }
		await sleep(1500);
		bursts += 1;
	}
	if (holding) await act('stop');
	return { ok: false, reason: `timed out walking into reach (last ${dist} m)`, trail, turns, bursts, stalls, target };
}

// Declarative waits: a predicate on the observation, never a wall-clock
// displacement (fps changes the distance, not the state).
async function waitFor(spec, timeoutMs) {
	const end = Date.now() + timeoutMs;
	const [key, want] = String(spec).split(':');
	let last = null;
	while (Date.now() < end) {
		const s = await observe();
		last = s;
		if (key === 'in_world' && s.in_world === true) return { ok: true, snap: s };
		if (key === 'out_of_world' && s.in_world === false) return { ok: true, snap: s };
		if (key === 'scene' && String(s.scene).toLowerCase() === String(want || '').toLowerCase()) return { ok: true, snap: s };
		if (key === 'label' && !resolve(s, want || '').missing) return { ok: true, snap: s };
		if (key === 'gone' && resolve(s, want || '').missing) return { ok: true, snap: s };
		if (key === 'moving' && s.player && s.player.moving === true) return { ok: true, snap: s };
		if (key === 'still' && s.player && s.player.moving === false) return { ok: true, snap: s };
		await sleep(250);
	}
	return { ok: false, reason: `timed out after ${timeoutMs} ms waiting for ${spec}`, last };
}

async function command(cmd) {
	const t = cmd.cmd;
	if (t === 'status') {
		const s = page ? await observe().catch(() => null) : null;
		return {
			ok: true, ready: !!page, target: TARGET, url: page ? page.url() : null,
			pid: process.pid, port: PORT, cdp_port: CDP_PORT || null, uptime_s: Math.round((Date.now() - bootedAt) / 1000),
			scene: s ? s.scene : null, in_world: s ? s.in_world : false,
		};
	}
	if (!page) return { ok: false, reason: 'session is still booting' };
	if (t === 'observe') return observe();
	if (t === 'events') return { ok: true, events: await events(cmd.since) };
	if (t === 'read') {
		const s = await observe();
		return { ok: true, scene: s.scene, in_world: s.in_world, focus: s.focus, lines: reading(s), snap: s };
	}
	if (t === 'wait') return waitFor(cmd.spec, cmd.timeout_ms || 60000);
	if (t === 'act') {
		const s = await observe();
		let id = cmd.id;
		let label = cmd.label;
		if (!id) {
			const r = resolve(s, cmd.label);
			if (r.ambiguous) return { ok: false, reason: `ambiguous label "${cmd.label}"`, candidates: r.ambiguous.map((a) => a.action) };
			if (r.missing) return { ok: false, reason: `no action labelled "${cmd.label}"` };
			id = r.hit.id;
			label = r.hit.action;
		}
		const args = {};
		if (cmd.verb) args.verb = cmd.verb;
		if (cmd.value !== undefined) args.value = cmd.value;
		// A skill SLOT is the one number the door's attack verb takes: the
		// hotbar shows eight, and a body's own list can be longer (the general
		// verbs come first), so a caller has to be able to name a slot the bar
		// does not draw. Sent as a number, never a string.
		if (cmd.skill !== undefined && cmd.skill !== null) args.skill = Number(cmd.skill);
		const res = await act(id, args);
		return { ...res, label, id };
	}
	if (t === 'scroll') {
		// The wheel and a finger drag both move a body; a rig has neither, so
		// a list taller than its viewport was unreachable (the equipment tab
		// drew 9 of 16 rows and the TABLET was below the cut). The verb moves
		// the SAME scroll_vertical the wheel moves and answers where it
		// landed, so "already at the end" is a value and not a silent no-op.
		const s = await observe();
		let id = cmd.id;
		let label = cmd.label;
		if (!id) {
			const r = resolve(s, cmd.label);
			if (r.ambiguous) return { ok: false, reason: `ambiguous label "${cmd.label}"`, candidates: r.ambiguous.map((a) => a.action) };
			if (r.missing) return { ok: false, reason: `no action labelled "${cmd.label}"` };
			id = r.hit.id;
			label = r.hit.action;
		}
		const value = cmd.to ? { to: cmd.to }
			: (cmd.fraction !== undefined ? { fraction: Number(cmd.fraction) } : { notches: Number(cmd.notches) || 3 });
		const res = await act(id, { verb: 'scroll', value });
		return { ...res, label, id };
	}
	if (t === 'fps') {
		// How many frames did the PAGE draw? A client that answers observe()
		// in 150 ms but processes a click 16 s later is not hung -- it is
		// drawing one frame every 16 s, and a player calls that a freeze.
		const seconds = Math.max(1, Math.min(60, Number(cmd.seconds) || 5));
		const counted = await page.evaluate((ms) => new Promise((resolve) => {
			let frames = 0;
			const start = performance.now();
			const tick = () => {
				frames += 1;
				if (performance.now() - start < ms) requestAnimationFrame(tick);
				else resolve({ frames, ms: performance.now() - start });
			};
			requestAnimationFrame(tick);
		}), seconds * 1000);
		return { ok: true, frames: counted.frames, seconds: +(counted.ms / 1000).toFixed(2), fps: +(counted.frames / (counted.ms / 1000)).toFixed(3) };
	}
	if (t === 'click') {
		// A real pointer press at the control's own centre. The rect comes from
		// the a11y stream; a handle with no published rect is refused by name
		// rather than clicked at a guessed point.
		const s = await observe();
		let id = cmd.id;
		let label = cmd.label;
		if (!id) {
			const r = resolve(s, cmd.label);
			if (r.ambiguous) return { ok: false, reason: `ambiguous label "${cmd.label}"`, candidates: r.ambiguous.map((a) => a.action) };
			if (r.missing) return { ok: false, reason: `no action labelled "${cmd.label}"` };
			id = r.hit.id;
			label = r.hit.action;
		}
		const rect = a11yRects.get(id);
		if (!rect) return { ok: false, reason: `no published rect for ${id} (the a11y stream did not name this control yet)` };
		const x = rect.x + rect.w / 2;
		const y = rect.y + rect.h / 2;
		// A RIGHT press is how a player opens the world's context menu
		// (`globe_player._unhandled_input` -> `_handle_right_click`), so the
		// rig can take the same path a player does.
		const button = cmd.button === 'right' ? 'right' : 'left';
		await page.mouse.click(x, y, { button });
		return { ok: true, id, label, button, x: Math.round(x), y: Math.round(y), rect };
	}
	// THE AIM VERB. A body's camera is its look law: the globe body re-derives
	// its pivot basis from look_yaw/look_pitch every physics frame, so a rig
	// that cannot turn cannot aim, and round 82 watched a fight walk AWAY from
	// its target because `forward` is relative to a facing nobody had set.
	// The door's `look` takes MILLIRADIANS; the CLI speaks degrees, so the
	// conversion lives here and nowhere else.
	if (t === 'turn') {
		const deg = Number(cmd.deg);
		if (!Number.isFinite(deg) || deg === 0) return { ok: false, reason: 'turn needs a non-zero angle in degrees' };
		// Degrees -> milliradians: 1 deg = 0.0174533 rad = 17.4533 mrad. Sending
		// `deg * 1000` was measured live on 2026-12-12 as 30 -> 1718.87 deg
		// applied (30 RADIANS), because 1000 is 3.6x too large by definition.
		const res = await act('look', { yaw: deg * Math.PI / 180 * 1000, pitch: 0 });
		return { ...res, deg };
	}
	if (t === 'approach') return approach(cmd);
	if (t === 'move') {
		const dir = cmd.dir || 'forward';
		const res = await act('move', { [dir]: 1 });
		return { ...res, dir };
	}
	if (t === 'halt') return act('stop');
	if (t === 'shot') return shot({ out: cmd.out, label: cmd.label });
	if (t === 'quit') {
		setTimeout(() => shutdown(0), 50);
		return { ok: true, reason: 'stopping' };
	}
	return { ok: false, reason: 'unknown command ' + t };
}

// ------------------------------------------------------------------- boot ---
async function boot() {
	const { chromium } = loadPlaywright();
	let base = null;
	if (TARGET === 'local') {
		staticSrv = staticServer(path.join(ROOT, 'web'));
		await new Promise((r) => staticSrv.listen(0, '127.0.0.1', r));
		base = 'http://127.0.0.1:' + staticSrv.address().port;
	} else {
		base = LIVE_URL.replace(/\/$/, '');
	}
	const launchOpts = {
		headless: !HEADED,
		args: ['--no-sandbox', '--disable-dev-shm-usage', '--disable-gpu-sandbox', '--enable-unsafe-swiftshader'],
	};
	if (CDP_PORT) launchOpts.args.push('--remote-debugging-port=' + CDP_PORT);
	// Browser discovery, in order: explicit PROBE_CHROME, a system chrome, then
	// playwright's own cache. `play` must work with no env setup.
	const chromeCandidates = [process.env.PROBE_CHROME, '/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable'].filter(Boolean);
	const chromePath = chromeCandidates.find((p) => { try { return fs.existsSync(p); } catch { return false; } });
	if (chromePath) launchOpts.executablePath = chromePath;
	browser = await chromium.launch(launchOpts);
	page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
	if (CONSOLE_LOG) {
		try { fs.writeFileSync(CONSOLE_LOG, ''); } catch { /* best effort */ }
		page.on('console', (m) => { const t = m.text(); rememberRect(t); logConsole(m.type(), t); });
		page.on('pageerror', (e) => logConsole('pageerror', e && e.message ? e.message : String(e)));
		page.on('requestfailed', (r) => logConsole('requestfailed', `${r.url()} ${r.failure() ? r.failure().errorText : ''}`));
	}
	page.on('console', (m) => rememberRect(m.text()));
	// The agent surface is fail-closed in web/config.js; the operator opts in.
	// A play session IS the operator, so it appends the flag the same way the
	// probe does (per-session, never to the deployed config).
	await page.route('**/config.js', async (route) => {
		const resp = await route.fetch();
		const body = await resp.text();
		await route.fulfill({ response: resp, body: body + '\nwindow.SynmergiaConfig.agent = true;\n' });
	});
	await page.goto(base + '/index.html', { waitUntil: 'load', timeout: 60000 });
	const end = Date.now() + BOOT_SECONDS * 1000;
	while (Date.now() < end) {
		if (await page.evaluate(() => !!window.SynmergiaAgent).catch(() => false)) return;
		await sleep(500);
	}
	const where = CONSOLE_LOG ? ` (console: ${CONSOLE_LOG})` : ' (rerun with --console-log FILE for the page console)';
	throw new Error(`window.SynmergiaAgent never appeared in ${BOOT_SECONDS} s${where}`);
}

function shutdown(code) {
	try { if (browser) browser.close(); } catch { /* already gone */ }
	try { if (staticSrv) staticSrv.close(); } catch { /* already gone */ }
	try { fs.unlinkSync(STATE_PATH); } catch { /* not ours */ }
	process.exit(code);
}

// ------------------------------------------------------------------ serve ---
const api = http.createServer((req, res) => {
	if (req.method !== 'POST') { res.writeHead(405); res.end(); return; }
	let body = '';
	req.on('data', (c) => { body += c; });
	req.on('end', async () => {
		lastTouch = Date.now();
		let cmd = {};
		try { cmd = JSON.parse(body || '{}'); } catch { /* bad json */ }
		let out;
		try { out = await command(cmd); }
		catch (e) { out = { ok: false, reason: String(e && e.message ? e.message : e) }; }
		res.writeHead(200, { 'Content-Type': 'application/json' });
		res.end(JSON.stringify(out));
	});
});

// A stale socket from a killed session must not block a new one: walk forward
// a few ports and publish whichever one we actually got.
function listen(port, tries) {
	api.once('error', (e) => {
		if (e && e.code === 'EADDRINUSE' && tries > 0) { api.close(); listen(port + 1, tries - 1); return; }
		console.error('[session] cannot listen:', e && e.message ? e.message : e);
		shutdown(1);
	});
	api.listen(port, '127.0.0.1', () => {
		const got = api.address().port;
		fs.writeFileSync(STATE_PATH, JSON.stringify({ port: got, pid: process.pid, target: TARGET, started: Date.now() }));
		console.log(`[session] ready on 127.0.0.1:${got} (target=${TARGET}, pid=${process.pid})`);
	});
}

(async () => {
	try {
		await boot();
	} catch (e) {
		console.error('[session] boot failed:', e && e.message ? e.message : e);
		shutdown(1);
		return;
	}
	listen(PORT, 9);
	setInterval(() => {
		if (Date.now() - lastTouch > IDLE_MS) {
			console.log('[session] idle timeout, shutting down');
			shutdown(0);
		}
	}, 60000);
})();

process.on('SIGTERM', () => shutdown(0));
process.on('SIGINT', () => shutdown(0));
