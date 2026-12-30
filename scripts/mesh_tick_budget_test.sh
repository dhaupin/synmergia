#!/bin/sh
# mesh_tick_budget_test.sh -- T151-SYN-16B6T round 10 shard tick-budget proof.
#
# Runs the deterministic mesh_tick_budget_probe.gd under the minimal shard
# project: same final world state, peer broadcast state and ordered route
# sequence with and without a 500 ms injected external stall, all queues
# drained, every tick's work within 50 ms.
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if ! command -v godot >/dev/null 2>&1 && [ -x "$HOME/.local/bin/godot" ]; then
	PATH="$HOME/.local/bin:$PATH"
	export PATH
fi
exec godot --headless --path "$ROOT_DIR/srv/scale_shard" \
	--script "$ROOT_DIR/game/tests/support/mesh_tick_budget_probe.gd"
