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

exec node "$CLI" check "$STORE" --strict --reports "$STORE/reports"
