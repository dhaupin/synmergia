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
// so the local server sends the COOP/COEP headers the threaded build needs.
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

// The perf receipt, in-page. The page's renderer is real (WebGL2), so this is
// where draw_calls / primitives / video_mem mean something -- a headless host
// runs the dummy driver and honestly answers 0 for all three. The engine block
// is the SAME table the HTTP door serves (PerfReceipt.block); the page block is
// the browser's own half (rAF frame rate + JS heap), which the engine cannot see.
async function perf(seconds = 3) {
    const engine = asObj(await page.evaluate(() => {
        const hooks = window.SynmergiaAgent;
        if (!hooks || typeof hooks.perf !== 'function') return JSON.stringify({ ok: false, reason: 'the page carries no perf hook' });
        return hooks.perf();
    }));
    const counted = await page.evaluate((ms) => new Promise((resolve) => {
        let frames = 0;
        const start = performance.now();
        const tick = () => {
            frames += 1;
            if (performance.now() - start < ms) requestAnimationFrame(tick);
            else resolve({ frames, ms: performance.now() - start });
        };
        requestAnimationFrame(tick);
    }), Math.max(1, Math.min(60, Number(seconds) || 3)) * 1000);
    const heap = await page.evaluate(() => (performance.memory
        ? { used_mb: +(performance.memory.usedJSHeapSize / 1048576).toFixed(1),
            limit_mb: +(performance.memory.jsHeapSizeLimit / 1048576).toFixed(1) }
        : null));
    return {
        ok: engine.ok !== false,
        engine,
        page: {
            frames: counted.frames,
            seconds: +(counted.ms / 1000).toFixed(2),
            fps: +(counted.frames / (counted.ms / 1000)).toFixed(2),
            heap,
        },
    };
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

// Walk a body into reach of its target, and let the DOOR do the walking.
//
// Round 97-98 taught this rig to steer (`look` + `move`) and to side-step a
// blocker. That law then lived in THREE places: the door's `walk_to`, the
// `test_walk_stall` gate and this file -- with three different flat-sample
// counts (6, 3, 2). Three copies of one law disagree by construction, so the
// copies are gone. `approach` asks the door to walk, reads the door's own
// answer (`arrived`, `distance_m`, `reason`, `detours`) and only then casts.
//
// The page cannot await across the wasm boundary, so the walk is SUBMITTED and
// POLLED: the same two calls the TCP door makes (`submit` -> `poll`), and the
// same one law either way.
//
// A slow page is not a second law. `walk_to` is bounded in wall-clock time, so
// a host that draws a few frames a second can end `timed out` with the gap
// closed and the body closer. The loop asks again while the gap keeps falling
// and the caller's own deadline holds. A `stalled` answer is the door saying
// something is in the way: it is reported exactly as the door wrote it.
const WALK_POLL_MS = 250
// The door's ceiling is 25 s, so the page waits a little longer than that
// before it decides the answer is never coming.
const WALK_WAIT_MS = 30000

async function walkTo(args) {
	const sub = asObj(await page.evaluate((a) => window.SynmergiaAgent.submit('act', { id: 'walk_to', args: a }), args));
	const rid = Number(sub.id);
	if (!sub.ok || !Number.isFinite(rid)) {
		return { ok: false, arrived: false, reason: 'the page refused the walk: ' + String(sub.reason || 'no request id') };
	}
	const end = Date.now() + WALK_WAIT_MS;
	while (Date.now() < end) {
		const got = asObj(await page.evaluate((r) => window.SynmergiaAgent.poll(r), rid));
		const reply = got && got.reply && typeof got.reply === 'object' ? got.reply : null;
		// `pending` is the answer's own word for "not yet": an empty reply is
		// never read as an arrival.
		if (reply && Object.keys(reply).length) return reply;
		await sleep(WALK_POLL_MS);
	}
	// Nothing came back: drop the id so a late answer has nowhere to sit.
	try { await page.evaluate((r) => window.SynmergiaAgent.drop(r), rid); } catch { /* page gone */ }
	return { ok: false, arrived: false, reason: 'the page never answered the walk within ' + Math.round(WALK_WAIT_MS / 1000) + ' s' };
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
	const walks = [];
	// The gaps the door reported, in order: the same `trail` the old loop
	// printed, now the DOOR's numbers instead of the rig's.
	const trail = [];
	let lastGap = null;
	while (Date.now() < end) {
		// A fresh observation is where the walk comes from: the door takes a
		// handle (the body) or a point, and both ride this one snapshot.
		const nav = await observe();
		if (!nav.target) {
			return { ok: false, reason: `the target ${target} went away before the walk reached it`, walks, trail, bursts: walks.length, target };
		}
		const t = nav.target;
		const aim = t.id ? { handle: String(t.id), stand: reach }
			: (t.position ? { at: t.position, stand: reach } : null);
		if (!aim) {
			return { ok: false, reason: 'the wire answers no way to reach the target (no handle, no point)', walks, trail, bursts: walks.length, target };
		}
		const walk = await walkTo(aim);
		walks.push({
			arrived: walk.arrived === true,
			distance_m: walk.distance_m,
			detours: walk.detours,
			reason: String(walk.reason || ''),
		});
		const gap = Number(walk.distance_m);
		if (Number.isFinite(gap)) trail.push(+gap.toFixed(2));
		const brief = { walks, trail, bursts: walks.length, target };
		if (walk.arrived === true) {
			// The door says the body STANDS in reach; the cast is the proof the
			// body is close enough to act, and its refusal carries the distance.
			const cast = await act('attack', { skill: slot });
			if (cast.ok === true) {
				return { ok: true, landed: true, distance: Number.isFinite(gap) ? +gap.toFixed(2) : null, cast, ...brief };
			}
			const refusal = String(cast.reason || '');
			// A cooldown is not a distance refusal: wait it out, do not walk.
			if (/cool|cooldown/i.test(refusal)) { await sleep(700); continue; }
			// The mark moved out of reach while we walked: the door walks again.
			if (/m away/.test(refusal)) continue;
			return { ok: false, reason: 'the attack refused for another reason: ' + refusal, ...brief };
		}
		// The door's own sentence, verbatim. Only a TIMEOUT with progress is
		// retried (a slow host draws too few frames for one bounded walk); a
		// stall is the door reporting a blocker, and that is its answer.
		const why = String(walk.reason || 'the walk did not arrive');
		const fell = Number.isFinite(gap) && (lastGap === null || gap < lastGap - 0.05);
		if (Number.isFinite(gap)) lastGap = gap;
		if (why.startsWith('timed out') && fell && Date.now() < end) continue;
		return { ok: false, reason: why, ...brief };
	}
	return {
		ok: false,
		reason: walks.length ? String(walks[walks.length - 1].reason || 'the walk did not arrive')
			: `no walk was asked within ${Math.round((Number(cmd.timeout_ms) || 90000) / 1000)} s`,
		walks, trail, bursts: walks.length, target,
	};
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
	if (t === 'perf') {
		return await perf(cmd.seconds);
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
	if (t === 'goto' || t === 'go_to') return act('go_to', cmd.args && typeof cmd.args === 'object' ? cmd.args : {});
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
