# Contributing to Synmergia

Thanks for wanting to help build a world. Synmergia is a browser-first
MMORPG (Godot 4.7.2 + a React/TypeScript website) and it is open source
under the [MIT License](./LICENSE). This file is the practical path from
"clone" to "merged pull request."

By participating you agree to the [Code of Conduct](./CODE_OF_CONDUCT.md).

## Ways to help (you do not have to write engine code)

- **Engineers** — GDScript, the authoritative server, the frame.
- **Artists & modelers** — characters, creatures, gear, the look of the
  world (there is a Blender pipeline in `scripts/`).
- **World builders** — zones, quests, dungeons, and lore; it is all data
  under `game/data/`.
- **Architects** — spatial geometry, the state tree, orchestration.
- **Testers** — play it, break it, write a probe, file a clean report.
- **Idea people** — open an issue with the thing you would build.

Not sure where to start? Open an issue titled `Idea: ...` or
`Help wanted: ...` and describe it. Good ideas change the roadmap.

## Getting set up

You need **Godot 4.7.2** (the exact version matters — it matches the
`.tres` format writer across `game/data/`), **Node 20+**, and **bun** (or
npm). Python 3 is used by a couple of sidecar scripts.

The fastest path installs the whole toolchain from the repo alone:

```bash
bash ./scripts/setup-dev.sh            # base toolchain
bash ./scripts/setup-dev.sh --all      # + web export templates, blender, web probe
```

Add flags as you need them: `--with-templates` (web export),
`--with-blender` (3D pipeline), `--with-web-probe` (chromium). Use
`--dry-run` to see the plan first.

Then:

```bash
git clone https://github.com/dhaupin/synmergia.git
cd synmergia
bun install          # or: npm install
```

Open the `game/` folder in the Godot editor to work on the game. The
website lives in `src/` and builds with `npm run build`.

Full environment notes are in [DEVCODE.md](./DEVCODE.md); product and
architecture overview is in [README.md](./README.md).

## Running the tests

The game test suite runs headless:

```bash
sh ./scripts/godot_test_runner.sh            # the smoke set (15 tests, about a minute)
sh ./scripts/godot_test_runner.sh --set world --set combat   # the areas you touched
sh ./scripts/godot_test_runner.sh --all      # every test (parallel, 10-13 min)
sh ./scripts/godot_test_runner.sh probe_startup_flow   # one named probe
sh scripts/test_select.sh --explain          # which sets a diff actually needs
```

The website checks:

```bash
npm run lint      # tsc --noEmit
npm run build     # type-check + prestruct build (prerender)
```

**Tests are the arbiter.** A change is not done until the relevant probes
pass and the smoke set stays green. If you fix a bug, add or extend a
test that would have caught it.

## Models, rigs and animation

The game's bodies are GENERATED, not hand-modelled: a Blender script writes each
`.glb`, `scripts/model_import.sh` is the only door from a file into a
`ModelData` record, and `game/rigstruct/` is the rig/animation/emote law every
body is graded against (see its [README](./game/rigstruct/README.md)).

Gear is authored ONCE and fitted to any body: a body profile carries the
proportions, `gear_mount.gd` scales the one asset to the bone it hangs from. Do
not model a second sword for the other body type.

### 1. Install Blender

```bash
bash ./scripts/setup-dev.sh --with-blender   # normal path (asks sudo for system packages)
```

On a container or sandbox with no sudo, the Blender tarball is fine but its
X/GL libraries are not installed, and Blender fails with
`error while loading shared libraries: libX11.so.6`. Stage those libraries into
a directory you own -- nothing outside it is touched:

```bash
curl -LO https://download.blender.org/release/Blender4.3/blender-4.3.2-linux-x64.tar.xz
tar -xf blender-4.3.2-linux-x64.tar.xz
BLENDER_DEPS="$PWD/.blender-deps" sh ./scripts/stage_blender_deps.sh
export BLENDER_DEPS="$PWD/.blender-deps"
export LD_LIBRARY_PATH="$BLENDER_DEPS/usr/lib/x86_64-linux-gnu"
./blender-4.3.2-linux-x64/blender --version
```

That last command must print `Blender 4.3.2` (the version `setup-dev.sh` pins).
`stage_blender_deps.sh` is idempotent and refuses by name when it cannot do the
job -- no apt, no dpkg-deb, or a suite the archive does not serve.

### 2. Generate a body

```bash
BLENDER="$PWD/blender-4.3.2-linux-x64/blender"
"$BLENDER" --background --factory-startup --python scripts/gen_player_models.py            # all six bodies
"$BLENDER" --background --factory-startup --python scripts/gen_player_models.py -- human female
```

Ids are `player_<species>_<body_type>` (`akkan|human|synthetic` x `male|female`).
The generator is deterministic -- regenerating `player_human_female.glb`
reproduces the committed bytes, so `git status` stays clean -- and it refuses
by name when a profile's authored height and the built height differ by more
than 2%. Proportions live in `game/data/body/profiles.json`; a new body type is
a profile row, never a fourth generator.

### 3. Import and grade

```bash
godot --headless --path game --import          # Godot must see the new .glb
python3 game/rigstruct/validate.py game/data/models/players
```

Expect `rigstruct: 6/6 conform`. The validator needs neither Blender nor Godot.
Exit 0 conforms, 1 names each violation (model, bone or clip, what was
expected), 2 is a bad invocation.

### 4. Enemies and NPCs

```bash
BLENDER=$BLENDER sh ./scripts/build_enemy_models.sh   # generate -> import -> point model_id
```

That script reads each enemy's own authored plan (`animation_set`, `scale`), so
a new creature is a `.tres` row before it is a model. `scripts/model_import.sh`
refuses an id/filename mismatch (exit 2) rather than writing a record that
resolves to nothing.

### 5. Emotes

`game/rigstruct/emotes.json` is the registry (verb, clip, loop, interruptible,
cooldown). Adding an emote is a row plus a clip in the canon catalog; the chat
`/me` path plays it through `EmoteService`, which refuses an unknown verb or a
body missing the clip BY NAME and never falls back to idle.

## Conventions (these bite if you ignore them)

Read [AGENTS.md](./AGENTS.md) before touching GDScript — it is the
long-form style guide. The short version:

- **Tabs, not spaces, in `.gd` files.** Mixed indentation is a parse
  error in Godot 4.7.2.
- **ASCII only in source.** No emoji or smart quotes — they cause Godot
  import failures. The website and docs may use them; `.gd` files may not.
- **`extends` before `class_name`.** And never give a script a
  `class_name` equal to an autoload name.
- **Snake_case files**, `PascalCase` classes, past-tense signal names
  (`entity_spawned`).
- **Use the existing systems.** Data ids follow the prefixes documented in
  AGENTS.md (`npc_`, `quest_`, `zone_`, `wep_`, ...), and the naming lint
  enforces them — run `game/tests/test_data_naming_lint.gd` after adding
  or renaming any data id.
- Keep comments honest and minimal; do not narrate the diff.

## Pull requests

1. **Branch** off `staging` (the integration branch; `main` is promoted
   from it). Use a short descriptive
   name (`fix/aura-binding`, `feat/harvest-service`).
2. **Keep it focused.** One logical change per PR.
3. **Test it.** Say in the description what you ran and what passed.
4. **Describe it.** What changed, why, and how you verified. If it is a
   gameplay or balance change, say what a player will notice.
5. **Be patient and kind.** This is a small crew; reviews may take a bit.

**New work carries a task key.** Allocate one before branching with
`python3 scripts/task_ids.py next --lane SYN`, which asks the store's own door
(`npx @creadev.org/tasks mint --lane SYN`) and prints its answer -- the number
belongs to the store, so never compute one by hand or from an old board. Put
the key in the branch slug, PR title, commit subject, report or receipt
filename, and the row on the lane board. Add the row with the CLI (`npx
@creadev.org/tasks add --lane SYN`); `python3 scripts/task_ids.py check` and
`sh scripts/tasks_gate.sh` run in CI (`.github/workflows/task-ids.yml`).

CI runs the website build and lint, the Godot sets that
`scripts/test_select.sh` picks from your diff, the web PCK build and the
relative-Markdown link gate. Game-side changes are still verified by the
probe suite; run it locally before pushing so CI is not your first signal.

**A note for automation-opened PRs.** GitHub suppresses workflow runs for events
caused by the default `GITHUB_TOKEN`, so a PR opened by a bot or an agent can
show only `Cloudflare Pages` -- no `Godot Tests`. A
green tick on such a PR is not a verified PR.

`pr-gate-rescue.yml` closes that hole for branches in this repository: every 30
minutes it finds open PRs into `cairn` whose head has no `Godot Tests` run,
runs the same selection and runner, and posts a `Godot Tests` check on that
head (issue #198). It does not cover a **fork** head, because it holds
`checks: write` and will not check out untrusted code. So: if you opened the PR
with a token that suppresses events and your branch lives in a fork, run the
affected tests locally and say which ones in the description.

### Commit messages

Short imperative subject line (`fix(hud): un-dead the player buff bar`),
blank line, then body if it helps. Reference issues with `#123` when
relevant. If you can, add a `Signed-off-by:` line (a DCO-style
sign-off) — it certifies you wrote the change or have the right to
contribute it.

## Governance (who decides, and how a change gets in)

The short version, so nobody has to guess:

- **Maintainer.** Synmergia has a single maintainer (`@dhaupin`) who merges.
  Reviews are welcome, but the merge decision is theirs.
- **Two branches, one direction.** `staging` is the integration branch and the
  target for every pull request. `main` is **promoted from** `staging` in a
  squashed promote commit - pull requests against `main` are rejected.
- **One topic per branch, squashed on merge.** Keep a PR to one logical change
  (see [Pull requests](#pull-requests)). Several related fixes belong on one
  branch only when they share a cause; otherwise split them.
- **A receipt, not an assertion.** Every PR says what was run and what passed.
  "The default set stayed green" is a receipt; "should be fine" is not. If CI
  could not run on your PR (the `GITHUB_TOKEN` caveat above), run the affected
  tests locally and name them.
- **The gates.** `Godot Tests` (the runner sets in `scripts/testsets.conf`,
  picked per diff by `scripts/test_select.sh`), `Docs Link Gate` (relative
  Markdown links), the web PCK build, the lockfile guard and `Cloudflare
  Pages`. The slow wasm browser probes are local tools now, not CI jobs. A
  green tick on one gate is not a green PR.
- **Data and code have different owners.** Values, ids, prices, spawn tables
  and catalogs belong in `game/data/`; schemas, services and behaviour belong
  in `game/core/`. A PR that edits a value in a service will be asked to move
  it to a record.
- **Where to ask.** Open an issue - a question, an `Idea: ...` or a
  `Help wanted: ...` all work (see [Reporting bugs](#reporting-bugs) for the
  shape of a good report). Security issues go to [SECURITY.md](./SECURITY.md),
  never the public tracker.

Recent changes are listed newest-first in [CHANGELOG.md](./CHANGELOG.md); the
reasoning behind them is in [`labs/AGENTS_LOG.md`](./labs/AGENTS_LOG.md).

Do not hand-edit CHANGELOG.md for a normal change -- add a fragment
`changelog.d/<pr>-<slug>.md` instead (see
[changelog.d/README.md](./changelog.d/README.md)). One file per change means two
parallel PRs never collide on the single append point; `python3
scripts/fold_changelog.py` merges the fragments into `## Unreleased` before a
promote.

## Reporting bugs

Open a GitHub issue. A great report includes:

- What you did, what you expected, what happened.
- Steps to reproduce (the more exact, the better).
- Your environment (browser, OS; for engine bugs, the Godot version).
- Any error output from the console or `GameLog`.

Security issues do **not** go in the public tracker — see
[SECURITY.md](./SECURITY.md).

## Licensing of contributions

By submitting a contribution you agree it is licensed under the
project's [MIT License](./LICENSE) and that you have the right to
submit it. Do not paste in code or assets you did not write unless their
license is compatible and you note the source and license in the PR and
in [CREDITS.md](./CREDITS.md).

## Where things live

| Path | What |
|------|------|
| `game/` | the Godot project (the game itself) |
| `src/` | the website (React + Vite + Tailwind) |
| `web/` | the raw engine shell served at `/game/` |
| `game/data/` | canonical content: gameplay `.tres`, models, art, brand, textures, shaders |
| `labs/` | design docs and PRDs |
| `scripts/` | build, test, and generation scripts |

The split is deliberate: `game/core/` owns schemas, services and behavior;
`game/data/` owns the definable content -- ids, values, prices, spawn tables,
catalogs, paths, models, art, brand, textures and shaders. If a designer can
change it without changing behavior, it belongs in `game/data/`; resolve it
through `DataService` instead of re-inlining it in core.

Questions that are not a bug or a feature request are welcome in issues
too. Welcome aboard.
