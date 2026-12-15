#!/usr/bin/env node
// test_see_parity.mjs - one frame, one descriptor, whichever lane took it (#171).
//
// The door captures through the engine (`mode: "image"`, `provider: "engine"`);
// the rig and the probe capture through gamestruct's eyestruct adapter
// (`provider: "eyestruct"` / `"session"`). They must agree about what a frame
// IS: the same `mode` discriminator a client branches on (N39), the same
// skeletal floor, and no second capture path invented by a script.
//
// The Godot twin is `game/tests/test_agent_driver.gd::_leg_see` - it asserts the
// engine half on a real renderer; this asserts the adapter half and the wiring,
// so the two cannot drift apart between a Node run and an engine run.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');

// gamestruct is installed for the PROBE (`scripts/web_probe`, which pins the
// same version), not for this script's directory, so a bare import resolved
// from the root fails on a clean checkout. Resolve it from the probe package
// explicitly: an accidental global install can then never make this gate green.
const probeRequire = createRequire(join(ROOT, 'scripts/web_probe/package.json'));
let createSeeAdapter;
try {
    ({ createSeeAdapter } = probeRequire('gamestruct/adapters/eyestruct'));
} catch (err) {
    console.error('test_see_parity: gamestruct/adapters/eyestruct is not installed where the probe resolves it.');
    console.error('  looked from: scripts/web_probe/package.json');
    console.error('  reason:      ' + (err && err.message));
    console.error('  fix:         npm install --prefix scripts/web_probe');
    process.exit(1);
}
assert.equal(typeof createSeeAdapter, 'function', 'gamestruct exports the see adapter the probe uses');
const read = (rel) => readFileSync(join(ROOT, rel), 'utf8');

// The keys a client branches on. `mode` and `provider` are the ones this test
// exists for; the rest are the image's own answer.
const IMAGE_KEYS = ['ok', 'mode', 'provider', 'bytes', 'width', 'height'];

test('the adapter stamps the discriminator and the lane that took the frame', async () => {
    const see = createSeeAdapter({
        viewport: '1280x720',
        spot: async () => ({ file: 'labs/.eyes-candidates/spot-local__game_1.png', bytes: 4096, elementsMapped: 7 }),
    });
    const res = await see({ url: 'http://127.0.0.1:8138/index.html' });
    assert.equal(res.ok, true);
    for (const key of IMAGE_KEYS) assert.ok(key in res, 'the descriptor carries ' + key);
    assert.equal(res.mode, 'image', 'an image says it is one (N39: a client branches on mode)');
    assert.equal(res.provider, 'eyestruct', 'the frame names the lane that took it');
    assert.equal(res.bytes, 4096);
});

test('a host capture is not labelled eyestruct', async () => {
    const see = createSeeAdapter({
        captureSession: async () => ({ png: Buffer.alloc(4096, 7), width: 640, height: 360 }),
    });
    const res = await see({ session: 'http://127.0.0.1:9222', url: 'http://127.0.0.1:8138/' });
    assert.equal(res.ok, true);
    assert.equal(res.mode, 'image');
    assert.equal(res.provider, 'session', 'the host took this frame; the adapter did not');
});

test('the skeletal floor is the door\'s, on the captures the adapter owns', async () => {
    // A host capture is the adapter's to judge, and it keeps the door's 1 KiB
    // floor. A `spot` receipt is eyestruct's judgement (it refuses a blank frame
    // itself), so the adapter passes its bytes through rather than second-guess
    // a capture it did not take.
    const see = createSeeAdapter({ captureSession: async () => ({ png: Buffer.alloc(900, 7) }) });
    const res = await see({ session: 'http://127.0.0.1:9222' });
    assert.equal(res.ok, false);
    assert.match(res.reason, /CAPTURE_TOO_SKELETAL/);
    // The door's own floor, in its words, is the same 1 KiB (agent_driver.gd).
    const door = read('game/core/services/agent_driver.gd');
    assert.match(door, /size < 1024/, 'the door refuses a sub-1KiB frame too');
    assert.match(door, /buf\.size\(\) < 1024/, 'and so does the inline capture');
});

test('the door stamps mode and provider on both image modes', () => {
    const door = read('game/core/services/agent_driver.gd');
    const providers = door.match(/"provider": "engine"/g) || [];
    assert.equal(providers.length, 2, 'the path capture and the inline capture both name the engine');
    assert.match(door, /"mode": "image"/, 'the door keeps N39s discriminator');
});

test('the rig asks the door and never captures on its own', () => {
    const rig = read('scripts/agent_play/session.mjs');
    assert.doesNotMatch(rig, /page\.screenshot/, 'a second capture path is what this test exists to prevent');
    assert.match(rig, /window\.SynmergiaAgent\.see\(/, 'the rig asks the door for its frame');
    assert.match(rig, /createSeeAdapter/, 'and falls back to the family adapter, not to chromium directly');
});

test('one pin: the probe and the game install the same gamestruct', () => {
    // The probe is its own mini-package (playwright-core + eyestruct), and it now
    // imports the adapter, so it names gamestruct too. Two pins are fine; two
    // VERSIONS are drift, so this refuses the second one. The resolved specifier
    // above is the probe's, so this leg is what ties the gate to that copy.
    const pkg = JSON.parse(read('package.json'));
    const root = (pkg.dependencies || {}).gamestruct || (pkg.devDependencies || {}).gamestruct;
    const probe = JSON.parse(read('scripts/web_probe/package.json')).dependencies.gamestruct;
    assert.ok(root, 'the game names a gamestruct pin');
    assert.ok(probe, 'the probe names a gamestruct pin');
    assert.equal(probe, root, 'scripts/web_probe/package.json must pin the same gamestruct as the game');
    // The package's `exports` map hides `gamestruct/package.json`, so read the
    // installed record beside the adapter this gate actually resolved.
    const adapterPath = probeRequire.resolve('gamestruct/adapters/eyestruct');
    const pkgDir = dirname(dirname(dirname(adapterPath)));
    const installed = JSON.parse(readFileSync(join(pkgDir, 'package.json'), 'utf8'));
    const major = (v) => String(v).replace(/^[^0-9]*/, '').split('.')[0];
    assert.equal(major(installed.version), major(probe),
        'the installed gamestruct is the pinned major (probe ' + probe + ', installed ' + installed.version + ')');
});

test('the probe eye goes through the adapter, not a hand-rolled exec', () => {
    const probe = read('scripts/web_probe/probe_agent_wire.js');
    assert.doesNotMatch(probe, /execFile/, 'the probe used to shell eyestruct itself');
    assert.match(probe, /gamestruct\/adapters\/eyestruct/, 'the adapter owns the artifact name and the floor');
});
