#!/usr/bin/env node
// audit_rows.mjs - the a11y audit over the door's ROWS, offline (#175).
//
// The door serves `rows` (SPEC N32): the whole surface, not just the tab
// order. Folding them is gamestruct's job (`buildSurface`) and so is the law
// (`runAudit`, N30) - this gate adds a file boundary and nothing else, so the
// law keeps exactly one owner. A Godot test can write the rows it built and
// assert on this exit code; CI can run it over a captured fixture.
//
// Run: node scripts/audit_rows.mjs <rows.json|-> [--json]
//
//   rows.json   an array of rows, or the door's observe body ({ rows: [...] })
//   -           read stdin
//
// exit 0 clean, 1 problems (named), 2 no surface

import { readFileSync } from 'node:fs';
import { buildSurface } from 'gamestruct/surface';
import { runAudit } from 'gamestruct/audit';

function fail(message) {
    console.error('audit_rows: ' + message);
    return 2;
}

function readRows(source) {
    const raw = source === '-'
        ? readFileSync(0, 'utf8')
        : readFileSync(source, 'utf8');
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed;
    if (parsed && Array.isArray(parsed.rows)) return parsed.rows;
    throw new Error('expected an array of rows, or { rows: [...] }');
}

const args = process.argv.slice(2);
const json = args.includes('--json');
const source = args.find((a) => !a.startsWith('--'));

if (!source) {
    console.error('usage: node scripts/audit_rows.mjs <rows.json|-> [--json]');
    process.exit(2);
}

let rows;
try {
    rows = readRows(source);
} catch (err) {
    process.exit(fail(err.message));
}

// A surface with nothing on it is not a clean surface: it is a surface that
// never arrived. The door always serves at least one row in a live scene.
if (rows.length === 0) {
    process.exit(fail('no rows: the door served an empty surface'));
}

// The door is not here, so `act` is a stub: the audit's "declares no action"
// rule asks whether the bridge WIRES the verb, and the door wires every row it
// serves. Passing a stub keeps that leg honest without pretending to drive.
const bridge = buildSurface({ rows, name: 'synmergia-door', act: () => ({ ok: true }) });
const { exitCode, report } = await runAudit({ bridge });

if (json) {
    console.log(JSON.stringify({ rows: rows.length, ...report }, null, 2));
} else if (report.ok) {
    console.log(`PASS  ${rows.length} row(s) folded, ${report.nodes} node(s), 0 problem(s)`);
} else {
    for (const p of report.problems || []) console.log(`FAIL  ${p.id}  ${p.problem}`);
    console.log(`\n${(report.problems || []).length} problem(s) over ${rows.length} row(s)`);
}

process.exit(exitCode);
