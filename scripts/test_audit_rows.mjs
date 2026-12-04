// test_audit_rows.mjs - the rows gate's own legs (#175).
//
// The gate is thin on purpose: it folds the door's rows with gamestruct's
// `buildSurface` and asks gamestruct's `runAudit`. What is worth testing is
// that the fold keeps what the door meant (a live region stays live, a settable
// control keeps its verb) and that the law still bites when it should.
//
// Run: npm run test:audit-rows

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

import { buildSurface } from 'gamestruct/surface';
import { runAudit } from 'gamestruct/audit';
import { isLiveRole, LIVE_POLITENESS } from 'gamestruct/roles';

const HERE = dirname(fileURLToPath(import.meta.url));
const GATE = join(HERE, 'audit_rows.mjs');

const CLEAN = [
    { id: 'ui:HUD/Minimap/ZoomSlider', kind: 'slider', role: 'slider', name: 'Zoom', disabled: false, value: 1, min: 0, max: 2, actions: ['set_value'] },
    { id: 'ui:HUD/Chat/Input', kind: 'lineedit', role: 'textbox', name: 'Message', disabled: false, value: '', actions: ['set_value'] },
    { id: 'ui:HUD/Status', kind: 'label', role: 'status', name: 'You are dead', live: 'assertive' },
];

function withFile(rows) {
    const dir = mkdtempSync(join(tmpdir(), 'gs-rows-'));
    const file = join(dir, 'rows.json');
    writeFileSync(file, JSON.stringify(rows));
    return { file, done: () => rmSync(dir, { recursive: true, force: true }) };
}

function runGate(file) {
    const r = spawnSync(process.execPath, [GATE, file], { encoding: 'utf8', timeout: 30000 });
    return { code: r.status, stdout: r.stdout, stderr: r.stderr };
}

test('the fold keeps the door verbs and its live regions (N32)', () => {
    const bridge = buildSurface({ rows: CLEAN, act: () => ({ ok: true }) });
    const slider = bridge.tree.get('ui:HUD/Minimap/ZoomSlider');
    assert.ok(slider.actions.includes('set_value'), 'a slider keeps set_value');
    const status = bridge.tree.get('ui:HUD/Status');
    assert.equal(status.role, 'status');
    assert.ok(isLiveRole(status.role), 'a live region stays live through the fold');
    assert.equal(LIVE_POLITENESS[status.role], 'polite');

    // N32: a `live: true` row with no live role is promoted to `status`, and
    // an assertive announcement is a role (`alert`), not a boolean.
    const promoted = buildSurface({ rows: [{ id: 'ui:HUD/Toast', kind: 'label', name: 'Saved', live: true }], act: () => ({ ok: true }) });
    assert.equal(promoted.tree.get('ui:HUD/Toast').role, 'status');
    const alert = buildSurface({ rows: [{ id: 'ui:HUD/Dead', kind: 'label', role: 'alert', name: 'You are dead', live: true }], act: () => ({ ok: true }) });
    assert.equal(LIVE_POLITENESS[alert.tree.get('ui:HUD/Dead').role], 'assertive');
});

test('a clean surface is clean: exit 0', () => {
    const f = withFile(CLEAN);
    try {
        const r = runGate(f.file);
        assert.equal(r.code, 0, r.stdout + r.stderr);
        assert.match(r.stdout, /^PASS/);
    } finally { f.done(); }
});

test('a glyph label fails the gate and names the handle', () => {
    const rows = [...CLEAN, { id: 'ui:HUD/Pause', kind: 'button', role: 'button', name: 'P', disabled: false, actions: ['activate'] }];
    const f = withFile(rows);
    try {
        const r = runGate(f.file);
        assert.equal(r.code, 1, r.stdout);
        assert.match(r.stdout, /ui:HUD\/Pause/);
    } finally { f.done(); }
});

test('two controls with one name fail the gate', () => {
    const rows = [
        { id: 'ui:HUD/A', kind: 'button', role: 'button', name: 'Say', disabled: false, actions: ['activate'] },
        { id: 'ui:HUD/B', kind: 'button', role: 'button', name: 'Say', disabled: false, actions: ['activate'] },
    ];
    const f = withFile(rows);
    try {
        assert.equal(runGate(f.file).code, 1);
    } finally { f.done(); }
});

test('an empty surface is a refusal (exit 2), never a clean pass', () => {
    const f = withFile([]);
    try {
        const r = runGate(f.file);
        assert.equal(r.code, 2);
        assert.match(r.stderr, /no rows/);
    } finally { f.done(); }
});

test('the observe body is accepted as-is ({ rows })', () => {
    const f = withFile({ ok: true, scene: 'HUD', rows: CLEAN });
    try {
        assert.equal(runGate(f.file).code, 0);
    } finally { f.done(); }
});

test('the law is gamestruct-owned: runAudit reports the same verdict', async () => {
    const bridge = buildSurface({ rows: CLEAN, act: () => ({ ok: true }) });
    const { exitCode } = await runAudit({ bridge });
    assert.equal(exitCode, 0);
});
