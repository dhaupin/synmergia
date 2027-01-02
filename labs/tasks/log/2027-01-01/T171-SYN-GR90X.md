# T171-SYN-GR90X -- The Bench world is retired

Deleted `game/data/worlds/world_bench.tres` (a DEV_ONLY 100 m prototype globe whose
only consumers were probe stages) and every reference to it. `probe_world_lattice`
now asserts the shipped three (main, underworld, moon) and that no probe-only world
is declared. `test_bench_boot_law` is deleted with the record it graded; its
bench-independent legs (an unknown world id REFUSES the boot by name, an unnamed
100 m boot is the natural shell) are covered by `test_keyboard_loop` and
`probe_world_lattice`. `test_keyboard_loop` stages on the natural shell (no world
record). `test_village_frames` keeps every leg: the 100 m stage is now a FIXTURE
that authors its own paving (1.10 / 0.66 rad, 66 m fully flat), so the paved-stage
and natural-refusal controls still run. `probe_starter_village` boots the SHIPPED
world (`world_main` at 20 km) instead of the bench, which is more coverage than it
had: the capitol quarters now really build (4 of 4) and are measured -- the probe
had to move to the PLANET frame (`global_position - planet_center`), because the
floating origin translates `world_root`, so a global position is not a radius.
Graph side: the bench leaf left `scripts/gen-relations.mjs`, `game/data/relations.json`,
`game/data/leaf_manifest.json` and the `src/data/godot_data.json` mirror; the codex
counts are re-pinned (records 1731, edges 7165, orphans/leaves 107) with their shas.

Receipts: `probe_world_lattice` PASS, `test_village_frames` PASS (103 checks),
`probe_starter_village` PASS (82 checks), `test_keyboard_loop` PASS, smoke 26/27 with
`test_autoload_audit` red on the pristine cairn tip too (closure 129044 > 129000,
pre-existing), codex graph 17/17, `check:leaf-manifest` 107/107, `sync:data --check`,
`verify:codex` 19/19, `check:data-graph-docs` OK.
