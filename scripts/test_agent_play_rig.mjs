#!/usr/bin/env node
// test_agent_play_rig.mjs - the play rig must be able to reach the SHIPPED client
// and must say why when it cannot.
//
// Three laws, each learned from a run that looked like a frozen game:
//
// 1. `--target live` boots the client at /game/, not the site root. The root is
//    the marketing page: it has no Godot, never publishes window.SynmergiaAgent,
//    and the rig spent its whole boot budget reporting "never appeared" with an
//    empty console -- a wrong URL, read as a dead client.
// 2. A real pointer press is a separate instrument from activation by handle.
//    `act` emits `pressed` directly; a defect that lives in GUI input (a control
//    under the fold, an overlay eating clicks) is invisible to it. `click` asks
//    the page's own mouse, at the rect the a11y stream published.
// 3. A boot that fails says why. Without a console capture the rig could only
//    report "window.SynmergiaAgent never appeared".
//
// This pins the wiring, not a browser run: booting a wasm client costs a minute
// and belongs in a probe, not in a unit lane.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const read = (rel) => readFileSync(join(ROOT, rel), 'utf8');
const SESSION = read('scripts/agent_play/session.mjs');
const PLAY = read('scripts/agent_play/play.mjs');

test('the live target defaults to the /game/ client, not the site root', () => {
	const m = SESSION.match(/const LIVE_URL = flag\('url', '([^']+)'\)/);
	assert.ok(m, 'session.mjs must declare a default live URL');
	assert.match(m[1], /\/game$/, `the default live URL is ${m[1]}, which is not the shipped client`);
	assert.doesNotMatch(m[1], /^https?:\/\/[^/]+$/, 'a bare origin is the marketing page');
});

test('click is a real pointer press at the published rect', () => {
	assert.match(SESSION, /page\.mouse\.click\(/, 'the click command must use the page mouse');
	assert.match(SESSION, /a11yRects\.get\(/, 'the click command must read the rects the a11y stream published');
	assert.match(SESSION, /no published rect for/, 'a control with no rect must be refused by name, never guessed');
	assert.match(PLAY, /cmd: 'click'/, 'play.mjs must send the click command');
});

test('fps counts the frames the page drew', () => {
	assert.match(SESSION, /requestAnimationFrame\(tick\)/, 'fps must count real animation frames');
	assert.match(SESSION, /fps: \+\(counted\.frames/, 'fps must report a rate, not a frame count');
	assert.match(PLAY, /cmd: 'fps'/, 'play.mjs must send the fps command');
});

test('a failed boot names its console capture', () => {
	assert.match(SESSION, /--console-log FILE/, 'the boot failure must name the flag that keeps the reason');
	assert.match(SESSION, /page\.on\('pageerror'/, 'page errors must be captured');
	assert.match(PLAY, /'console-log'/, 'play.mjs must forward --console-log to the session');
});

test('per-tick chatter cannot fill the console budget', () => {
	assert.match(SESSION, /TickService\|GL Driver Message/, 'tick and GL chatter must be filtered out of the console log');
});

// 4. A body can be TURNED. Round 82 tried to fight and watched `forward` walk
//    away from the target, because the rig could move but not aim. The door's
//    `look` takes milliradians and the CLI speaks degrees, so exactly one place
//    converts -- and the conversion must stay at that boundary.
test('turn speaks degrees and the door hears milliradians', () => {
	assert.match(PLAY, /cmd: 'turn'/, 'play.mjs must send the turn command');
	// 1 deg is 0.0174533 rad, so a degree is 17.4533 milliradians. The first
	// version of this verb sent `deg * 1000`, and a live run on 2026-12-12
	// measured `turn 30` applying 1718.87 deg (30 RADIANS): 1000 is 3.6x too
	// large by definition. The conversion is pinned here at its real value.
	assert.match(SESSION, /act\('look', \{ yaw: deg \* Math\.PI \/ 180 \* 1000/, 'the session owns the degree -> milliradian conversion');
	assert.doesNotMatch(SESSION, /yaw: deg \* 1000/, 'a bare * 1000 turns degrees into radians (measured: 30 deg -> 1718.87 deg)');
	assert.match(SESSION, /turn needs a non-zero angle/, 'a zero or missing angle must be refused by name');
	assert.match(PLAY, /turn needs a non-zero angle/, 'the CLI refuses a bad angle before booting a session');
});

// 5. Walking into reach uses the GAME's answer, not a timer. The distance comes
//    from the attack refusal the player already reads.
test('approach reads the distance out of the game\'s own refusal', () => {
	assert.match(PLAY, /cmd: 'approach'/, 'play.mjs must send the approach command');
	assert.match(SESSION, /act\('attack', \{ skill/, 'the walk measures reach with the real attack verb');
	assert.match(SESSION, /m away/, 'the distance must come from the refusal text, not from a guess');
	assert.match(SESSION, /act\('stop'\)/, 'every burst must halt, so a walk cannot run on');
	assert.match(SESSION, /refused for another reason/, 'a refusal that is not about distance must say so');
});
