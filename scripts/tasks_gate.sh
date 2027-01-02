#!/bin/sh
# The task-store gate: `check --strict` on labs/tasks, pinned to 0.5.0.
#
# Why this is a script and not the one-liner: @creadev.org/tasks@0.5.0 decides
# whether to run by matching `process.argv[1]` against /cli\.(js|ts)$/, and npm
# installs the bin as a symlink named `creadev-tasks`. So `npx @creadev.org/tasks@0.5.0
# check ...` executes nothing and exits 0 -- a gate that can never fail. Resolve
# the real path, run that, and refuse to report a pass unless the CLI answers
# with the pinned version.
#
# Receipts are graded from labs/tasks/reports: labs/reports holds the
# pre-adoption receipts (T001..T162), whose keys are history, not rows.
set -eu

PIN=@creadev.org/tasks@0.5.0
VERSION=0.5.0
STORE=${1:-labs/tasks}

CLI=$(npm exec --yes --package="$PIN" -- sh -c 'readlink -f "$(command -v creadev-tasks)"' 2>/dev/null | tail -n 1)
if [ -z "${CLI:-}" ] || [ ! -f "$CLI" ]; then
    echo "tasks gate: could not resolve $PIN (got '${CLI:-}')" >&2
    exit 2
fi

ANSWERED=$(node "$CLI" --version 2>&1 || true)
if [ "$ANSWERED" != "$VERSION" ]; then
    echo "tasks gate: $PIN resolved to '$CLI' but --version answered '$ANSWERED'" >&2
    exit 2
fi

# The index (README.md's lane table) is DERIVED from the rows, so the gate
# regenerates it with the CLI's own writer instead of trusting a hand-updated
# line. Three consecutive merges left it one row behind and turned `cairn` red
# for every lane, because a stale index is a bookkeeping miss, not a defect in
# the PR that trips over it. `fmt` is NOT the door here: through npx it is a
# silent no-op (the argv guard below), so this uses the resolved CLI and
# `index`, which is the writer the file itself names.
#
# A lane that adds a row does not commit the index at all: it is generated and
# gitignored (T0G360-SYN-J5Z58). It used to be tracked, and the lane counts are
# ONE line per lane, so every row's status change rewrote the same line: 75 of
# 327 merges in five days carried the file and every open PR conflicted on it.
# Nothing is lost by dropping it from the tree -- this gate writes it before
# `check --strict` reads it, so a stale copy could never fail anyone.
index_sum() {
    [ -f "$STORE/README.md" ] && cksum "$STORE/README.md" | cut -d' ' -f1-2 || echo missing
}
BEFORE=$(index_sum)
if ! OUT=$(node "$CLI" index "$STORE" 2>&1); then
    echo "tasks gate: the index could not be regenerated -- the ROWS are the problem, not the index:" >&2
    echo "$OUT" >&2
    exit 2
fi
AFTER=$(index_sum)
if [ "$BEFORE" != "$AFTER" ]; then
    echo "tasks gate: index regenerated from the rows (it is generated, not tracked)" >&2
fi

# The day indexes are DERIVED from the round files (`log/<date>/<round>.md`), so
# they are regenerated here rather than hand-merged: the old append-per-date log
# conflicted on every cross-lane merge (`labs/prd-task-logs.md`). A lane that
# forgets to regenerate gets a warning, not a blocked merge -- the next run of
# this gate writes it.
if [ -f "$STORE/../scripts/tasks_log.py" ] || [ -f scripts/tasks_log.py ]; then
    if ! python3 scripts/tasks_log.py index --all --check >/dev/null 2>&1; then
        if python3 scripts/tasks_log.py index --all >/dev/null 2>&1; then
            echo "tasks gate: log indexes regenerated from the round files (they are generated, not tracked)" >&2
        else
            echo "tasks gate: the log indexes could not be regenerated" >&2
        fi
    fi
fi

exec node "$CLI" check "$STORE" --strict --reports "$STORE/reports"
