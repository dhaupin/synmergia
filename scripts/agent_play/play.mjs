#!/usr/bin/env node
// play - drive the running Synmergia wasm build the way a player does.
//
// Every command is a thin client of the persistent session
// (scripts/agent_play/session.mjs). The session is started on demand, so an
// agent can just call `play` and go.
//
//   play start [--target local|live] [--headed]   boot the game
//   play look                                    where am I (compact)
//   play read                                    the screen-reader view
//   play act "Enter World"                       activate by LABEL
//   play act "Username" --verb set_value --value hunter2
//   play click "Choose Human"                    a REAL pointer press at its centre
//   play click "Inspect Town Guard" --button right
//                                                a real RIGHT press (the world's
//                                                context menu, placed at the
//                                                canvas centre)
//   play fps [--seconds N]                        frames the PAGE drew, per second
//   play perf [--seconds N]                       the perf receipt: engine draw
//                                                calls / primitives / VRAM / heap
//                                                plus the page's rAF rate
//   play move forward|back|left|right            hold a movement input
//   play halt | play move halt|stop|stand|wait    release it (ONE halt law)
//   play turn <deg>                              turn the view by N degrees
//                                                (the door's `look`, whose unit
//                                                is milliradians)
//   play scroll <label> [--by N] [--to end|start] [--fraction 0.5]
//                                                move a scrollable list (a long
//                                                panel, the equipment rows). The
//                                                answer says where it landed, so
//                                                "already at the end" is not a
//                                                silent no-op.
//   play goto <kind> <value> [--stand M] [--player ID]
//                                                place the body on a mark without walking
//                                                (kind: at|gateway|zone|room|waypoint|npc|handle|mark)
//   play approach <label> [--slot N] [--reach M]  walk until skill N is in reach,
//                                                reading the game's own refusal
//                                                for the distance. N is the
//                                                door's 0-based bar index (0 is
//                                                the class kit's first skill).
//   play wait in_world | scene:LOBBY | label:"Create New" | moving
//   play events [--since N]                      live-region announcements
//   play shot [--out file.png]                   screenshot (for eyes)
//   play status | play quit                       session info / stop the session
//
// `play move stop` is the same command as `play halt`. `play stop` (no `move`)
// is the session alias of `quit` and existed first, so the two words differ
// ONLY by position: `move <word>` is movement, the bare word is the session.
//
// Any command accepts `--plan`: it prints the wire payload it would send and
// exits without booting a session. A typo is then a message, not a 60 s wait.
//
// Labels are what a screen reader announces, so the same command line works
// for a human with NVDA and for an agent with no eyes.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SESSION = path.join(HERE, 'session.mjs');
const STATE_PATH = path.join(os.tmpdir(), 'syn_agent_play.json');

const argv = process.argv.slice(2);
const cmd = argv[0];
const rest = argv.slice(1);
const flag = (name, dflt) => {
	const i = argv.indexOf('--' + name);
	return i >= 0 && argv[i + 1] ? argv[i + 1] : dflt;
};
const has = (name) => argv.includes('--' + name);
const JSON_OUT = has('json');
const positional = rest.filter((a, i) => !a.startsWith('--') && !(i > 0 && rest[i - 1].startsWith('--')));

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---- the verb table -------------------------------------------------------
// ONE place lists the words this CLI accepts. A stopping word said after
// `move` folds onto the ONE halt law (the session's `halt`, i.e. the door's
// `stop` verb): `play move halt` used to send `move {halt: 1}` and the door
// answered "unknown move key 'halt'", which reads like the game refused to
// stop. A direction that is not in the table is refused BY NAME here, before
// a session boots.
const HALT_WORDS = ['halt', 'stop', 'stand', 'wait'];
const DIR_WORDS = {
	forward: 'forward', fwd: 'forward',
	back: 'back', backward: 'back', reverse: 'back',
	left: 'left', strafe_left: 'left',
	right: 'right', strafe_right: 'right',
};
const COMMANDS = ['start', 'look', 'observe', 'read', 'status', 'events', 'wait', 'act',
	'click', 'scroll', 'fps', 'perf', 'move', 'halt', 'turn', 'goto', 'approach', 'shot', 'quit', 'stop', 'help'];

// The stopping words first: that is the command a caller gets wrong.
const MOVE_HELP = HALT_WORDS.concat(Object.keys(DIR_WORDS)).join(', ');

// Resolve a CLI word to the payload the session takes. No I/O, no session:
// this is the law a `--plan` run prints and the same law a live run sends.
function planFor(name, pos) {
	if (name === 'look' || name === 'observe') return { payload: { cmd: 'observe' } };
	if (name === 'read') return { payload: { cmd: 'read' } };
	if (name === 'status') return { payload: { cmd: 'status' } };
	if (name === 'events') return { payload: { cmd: 'events', since: flag('since', -1) } };
	if (name === 'wait') return { payload: { cmd: 'wait', spec: pos[0], timeout_ms: parseInt(flag('timeout', '60'), 10) * 1000 } };
	if (name === 'act') return { payload: { cmd: 'act', label: pos[0], id: flag('id', null), verb: flag('verb', null), value: flag('value', null), skill: flag('skill', null) } };
	if (name === 'click') return { payload: { cmd: 'click', label: pos[0], id: flag('id', null), button: flag('button', 'left') } };
	if (name === 'scroll') {
		// ONE word for the distance, like `move`'s directions: a rig says how
		// far in the same breath as what to scroll.
		const to = flag('to', null);
		if (to !== null && to !== 'end' && to !== 'start') {
			return { refusal: `unknown scroll word 'to:${to}' (use: end, start)` };
		}
		const by = flag('by', null);
		if (to === null && by !== null && (!Number.isFinite(Number(by)) || Number(by) === 0)) {
			return { refusal: `scroll --by needs a non-zero number of rows (got '${by}')` };
		}
		return { payload: {
			cmd: 'scroll', label: pos[0], id: flag('id', null),
			to, notches: by === null ? 3 : Number(by),
			fraction: flag('fraction', undefined) === undefined ? undefined : Number(flag('fraction')),
		} };
	}
	if (name === 'fps') return { payload: { cmd: 'fps', seconds: parseInt(flag('seconds', '5'), 10) } };
	// The receipt: the engine's own table (draw calls, primitives, VRAM, heap)
	// plus the page's rAF rate. A headless run answers 0 for the GPU fields --
	// this is the lane that can see them.
	if (name === 'perf') return { payload: { cmd: 'perf', seconds: parseInt(flag('seconds', '3'), 10) } };
	if (name === 'shot') return { payload: { cmd: 'shot', out: flag('out', null), label: flag('label', null) } };
	// The session verbs. `stop` (no `move`) has quit the session since before
	// the halt words existed, so it keeps that meaning; `move stop` is movement.
	if (name === 'quit' || name === 'stop') return { payload: { cmd: 'quit' } };
	if (name === 'start') return { payload: { cmd: 'status' }, boot: true };
	if (name === 'halt') return { payload: { cmd: 'halt' } };
	// `look` is already the observing word, so the AIM verb is `turn`. The
	// angle is degrees (what a person says) and the session converts it to the
	// door's milliradian wire unit -- the conversion is stated in ONE place.
	if (name === 'turn') {
		const deg = Number(pos[0]);
		if (!Number.isFinite(deg) || deg === 0) {
			return { refusal: `turn needs a non-zero angle in degrees (got '${pos[0] === undefined ? '' : pos[0]}')` };
		}
		return { payload: { cmd: 'turn', deg } };
	}
	if (name === 'goto' || name === 'go_to') {
		const kind = (pos[0] || '').toLowerCase();
		const value = pos.slice(1).join(' ');
		const kinds = ['at', 'gateway', 'zone', 'room', 'waypoint', 'npc', 'handle', 'mark'];
		if (!kinds.includes(kind)) {
			return { refusal: `goto needs a mark kind (${kinds.join(', ')}) and a value (got '${pos[0] || ''}')` };
		}
		if (!value) return { refusal: `goto ${kind} needs a value` };
		let markValue = value;
		if (kind === 'at') {
			const parts = value.split(',').map((n) => Number(n.trim()));
			if (parts.length !== 3 || parts.some((n) => !Number.isFinite(n))) {
				return { refusal: `goto at needs x,y,z in metres (got '${value}')` };
			}
			markValue = { x: parts[0], y: parts[1], z: parts[2] };
		}
		const args = { [kind]: markValue };
		const stand = flag('stand', null);
		if (stand !== null) {
			if (!Number.isFinite(Number(stand)) || Number(stand) < 0) return { refusal: `goto --stand needs a non-negative number (got '${stand}')` };
			args.stand = Number(stand);
		}
		const player = flag('player', null);
		if (player !== null) args.player = player;
		return { payload: { cmd: 'goto', args } };
	}
	if (name === 'approach') {
		return { payload: {
			cmd: 'approach', label: pos[0], id: flag('id', null),
			slot: Number(flag('slot', '0')), reach: Number(flag('reach', '2.5')),
			timeout_ms: parseInt(flag('timeout', '90'), 10) * 1000,
		} };
	}
	if (name === 'move') {
		const word = (pos[0] || 'forward').toLowerCase();
		if (HALT_WORDS.includes(word)) return { payload: { cmd: 'halt' }, alias: 'move ' + word + ' is halt' };
		if (!Object.prototype.hasOwnProperty.call(DIR_WORDS, word)) {
			return { refusal: `unknown move word '${word}' (use: ${MOVE_HELP})` };
		}
		return { payload: { cmd: 'move', dir: DIR_WORDS[word] } };
	}
	return { refusal: `unknown command '${name}' (use: ${COMMANDS.join(', ')})` };
}

function readState() {
	try { return JSON.parse(fs.readFileSync(STATE_PATH, 'utf8')); } catch { return null; }
}

function post(port, payload) {
	return new Promise((resolve, reject) => {
		const body = JSON.stringify(payload);
		const req = http.request({ host: '127.0.0.1', port, method: 'POST', path: '/', headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) } }, (res) => {
			let out = '';
			res.on('data', (c) => { out += c; });
			res.on('end', () => {
				try { resolve(JSON.parse(out)); } catch (e) { reject(new Error('bad response: ' + out.slice(0, 200))); }
			});
		});
		req.on('error', reject);
		req.end(body);
	});
}

async function livePort() {
	const st = readState();
	if (!st) return null;
	try { const s = await post(st.port, { cmd: 'status' }); return s && s.ready ? st.port : null; }
	catch { return null; }
}

async function startSession() {
	const args = [SESSION];
	for (const name of ['target', 'url', 'port', 'idle-minutes', 'cdp-port', 'console-log', 'console-max', 'boot-seconds']) {
		if (flag(name, null) !== null) args.push('--' + name, flag(name));
	}
	if (has('headed')) args.push('--headed');
	// Keep the child's own log: an auto-started session that dies must leave a
	// reason behind, not just "did not come up".
	const logPath = path.join(os.tmpdir(), 'syn_agent_play_session.log');
	const fd = fs.openSync(logPath, 'w');
	const child = spawn(process.execPath, args, { detached: true, stdio: ['ignore', fd, fd] });
	child.unref();
	const end = Date.now() + 200000;
	process.stderr.write('[play] booting the game (software GL, ~40-60 s)... log: ' + logPath + '\n');
	while (Date.now() < end) {
		const port = await livePort();
		if (port) return port;
		await sleep(1000);
	}
	let tail = '';
	try { tail = fs.readFileSync(logPath, 'utf8').split('\n').slice(-12).join('\n'); } catch { /* no log */ }
	throw new Error('the session did not come up. Last lines of ' + logPath + ':\n' + tail);
}

async function ensure() {
	let port = await livePort();
	if (!port) port = await startSession();
	return port;
}

function print(obj) {
	if (JSON_OUT) { console.log(JSON.stringify(obj, null, 2)); return; }
	if (obj.ok === false) {
		console.log('no: ' + (obj.reason || 'refused'));
		if (obj.candidates) for (const c of obj.candidates) console.log('  candidate: ' + c);
		if (obj.last) printLook(obj.last);
		process.exitCode = 1;
		return;
	}
	console.log(JSON.stringify(obj, null, 2));
}

function printLook(s) {
	if (!s) return;
	console.log(`scene: ${s.scene}${s.in_world ? ' (in world)' : ''}`);
	if (s.player) {
		const p = s.player;
		const who = [p.character_name || p.name || p.id || 'body'];
		if (p.class || p.char_class) who.push('class ' + (p.class || p.char_class));
		if (p.species) who.push(p.species);
		if (p.level) who.push('level ' + p.level);
		who.push(`hp ${p.health}/${p.max_health}`);
		if (p.mana !== undefined) who.push('mana ' + p.mana);
		if (p.is_dead) who.push('DEAD');
		if (p.on_ground === false) who.push('airborne');
		if (p.moving) who.push(`moving ${p.speed} m/s`);
		console.log('body:  ' + who.join(', '));
		if (p.position) console.log(`at:    ${p.position.x.toFixed(2)}, ${p.position.y.toFixed(2)}, ${p.position.z.toFixed(2)}`);
	}
	if (s.target) console.log(`target: ${s.target.name} <${s.target.id}>`);
	const actions = s.actions || [];
	console.log(`actions (${actions.length}), focus: ${s.focus || 'none'}`);
	for (const a of actions.slice(0, 24)) {
		const bits = [];
		if (a.focused) bits.push('focused');
		if (a.disabled) bits.push('unavailable');
		if (a.value) bits.push('value "' + (a.value === '<set>' ? '(set)' : a.value) + '"');
		console.log(`  ${a.action}${a.detail ? ' - ' + a.detail : ''}${bits.length ? ' [' + bits.join(', ') + ']' : ''}`);
	}
	if (actions.length > 24) console.log(`  ... ${actions.length - 24} more (use \`read\` or --json)`);
}

(async () => {
	if (!cmd || cmd === 'help' || cmd === '--help') {
		const src = fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n').slice(1);
		const help = [];
		for (const line of src) {
			if (!line.startsWith('//')) break;
			help.push(line.replace(/^\/\/ ?/, ''));
		}
		console.log(help.join('\n'));
		return;
	}

	// Resolve the word FIRST: a typo must name itself, not cost a boot.
	const plan = planFor(cmd, positional);
	if (plan.refusal) {
		console.error('no: ' + plan.refusal);
		process.exitCode = 2;
		return;
	}
	if (has('plan')) {
		console.log(JSON.stringify(plan.boot ? { boot: 'session', then: plan.payload } : plan.payload));
		return;
	}
	if (plan.alias) process.stderr.write('[play] ' + plan.alias + '\n');
	// What the answer is ABOUT: `move stop` answers as a halt.
	const shown = plan.payload.cmd === 'halt' && cmd !== 'halt' ? 'halt' : cmd;

	if (cmd === 'quit' || cmd === 'stop') {
		const port = await livePort();
		if (!port) { console.log('no session running'); return; }
		console.log(JSON.stringify(await post(port, { cmd: 'quit' })));
		return;
	}

	const port = await ensure();
	if (cmd === 'start') {
		console.log(JSON.stringify(await post(port, { cmd: 'status' }), null, 2));
		return;
	}

	const res = await post(port, plan.payload);

	if (shown === 'look' || shown === 'observe') {
		if (JSON_OUT || res.ok === false) print(res); else printLook(res);
		return;
	}
	if (shown === 'read') {
		if (JSON_OUT || res.ok === false) { print(res); return; }
		console.log(`${res.scene}${res.in_world ? ' (in world)' : ''}`);
		for (const line of res.lines || []) console.log('  ' + line);
		return;
	}
	if (shown === 'wait' && res.ok && res.snap) { if (JSON_OUT) print(res); else console.log('yes: ' + plan.payload.spec); return; }
	if (shown === 'act' && res.ok && !JSON_OUT) { console.log('yes: ' + (res.label || res.handle || plan.payload.label)); return; }
	if (shown === 'click' && res.ok && !JSON_OUT) { console.log(`yes: clicked ${res.x},${res.y} (${res.label || res.id})`); return; }
	if (shown === 'scroll' && res.ok && !JSON_OUT) {
		console.log(`yes: scrolled to ${res.scroll_vertical} of ${res.max}${res.at_end ? ' (at the end)' : ''} (moved ${res.moved})`);
		return;
	}
	if (shown === 'perf' && !JSON_OUT) {
		if (res.ok === false) { print(res); return; }
		const e = res.engine || {};
		const p = res.page || {};
		console.log(`engine: ${e.fps} fps (${e.frame_ms} ms), ${e.draw_calls} draw calls, ${e.primitives} primitives`);
		console.log(`gpu:    ${e.video_mem_mb} MB VRAM, ${e.memory_mb} MB static, ${e.nodes} nodes / ${e.objects} objects`);
		console.log(`page:   ${p.fps} rAF fps over ${p.seconds}s${p.heap ? `, ${p.heap.used_mb} MB JS heap (limit ${p.heap.limit_mb} MB)` : ''}`);
		return;
	}
	if (shown === 'move' && res.ok && !JSON_OUT) { console.log('yes: holding ' + res.dir); return; }
	if (shown === 'halt' && res.ok && !JSON_OUT) { console.log('yes: stopped'); return; }
	if (shown === 'turn' && res.ok && !JSON_OUT) {
		console.log(`yes: turned ${res.deg} deg (the door applied ${Number(res.yaw_deg || 0).toFixed(2)} deg)`);
		return;
	}
	if ((shown === 'goto' || shown === 'go_to') && !JSON_OUT) {
		if (res.ok !== true) { print(res); return; }
		const p = res.position || {};
		const xyz = [p.x, p.y, p.z].map((n) => Number(n || 0).toFixed(2)).join(', ');
		console.log(`yes: placed at ${xyz} (${res.zone_id || 'no zone'}) [${res.kind || 'mark'}: ${res.target || ''}]`);
		return;
	}
	if (shown === 'approach' && !JSON_OUT) {
		if (res.ok !== true) { print(res); return; }
		console.log(`yes: ${res.landed ? 'a hit landed' : 'in reach'} at ${res.distance} m after ${res.bursts} burst(s)`);
		if (res.trail && res.trail.length) console.log('walk: ' + res.trail.join(' -> '));
		return;
	}
	print(res);
})().catch((e) => { console.error('play: ' + (e && e.message ? e.message : e)); process.exit(1); });
