# Web probe rig: playwright-core + chromium against the live WASM export

The acceptance vehicle for the Accessibility + Agent-Action layer
(`labs/prd-accessibility.md`). The probes boot the REAL web export in a
real chromium and act through the game's own agent wire and accessibility
tree.

The old one-off journey probes (boot smoke, a11y journey, mount journey) are
retired. A label-driven play-through now runs through
`scripts/agent_play/play.mjs` (see `scripts/agent_play/README.md`); the
in-page wire (`window.SynmergiaAgent`) plus gamestruct/eyestruct cover the
same ground with fewer copies.

## Layout

| File | What it does |
|------|--------------|
| `probe_agent_wire.js` | The CI end-to-end oracle: drives the real wasm export through `window.SynmergiaAgent` by stable handle (menu -> register -> lobby -> species -> class -> world, then a world verb), and proves locomotion by state transition. Gated in `web-ci.yml` (`probe-agent-wire`). |
| `a11y_pass.mjs` | Website a11y pass: fetches the live surfaces and holds the structural invariants (`npm run a11y:pass`). |
| `a11y_tree.mjs` | Website a11y tree: drives Chromium over CDP and asserts the computed accessibility tree (`npm run a11y:tree`; `--self-test` runs in `web-ci.yml`). |
| `test_*.mjs` | Node unit tests for the shell, R2 functions, embedded bundle, gate and Vite route. |

## Setup

1. Node 18+ (22 tested).
2. `bun install` (or `npm install`) in this directory for
   `playwright-core`.
3. A chromium build. playwright-core resolves its browser cache
   automatically (`~/.cache/ms-playwright`); override with
   `PROBE_CHROME=/path/to/chrome`.

The probes run **headless by default** and need no display server: chrome's
own swiftshader supplies WebGL2, so `xvfb` and `mesa-vulkan-drivers` are not
required (installing a Vulkan stack in a sandbox has taken whole sessions
down). Set `PROBE_HEADED=1` to watch a run in a real window.

## Run (from the repo root)

    sh scripts/pack_web.sh                           # refresh web/game.pck
    node scripts/web_probe/probe_agent_wire.js

`probe_agent_wire.js` is gated in CI (`web-ci.yml`, job `probe-agent-wire`)
against the wasm bundle the export job produces, and takes ~3 min.

To drive the export by label instead, use `node scripts/agent_play/play.mjs`
(`start`, `look`, `read`, `act "<label>"`, `shot`).

## Env vars

| Var | Default | Purpose |
|-----|---------|---------|
| `PROBE_CHROME` | playwright browser cache | chromium binary to launch |
| `PROBE_PORT` | 8138 | local static server port |
| `PROBE_WEB` | `<cwd>/web` | export directory to serve |
| `PROBE_OUT` | `/tmp` | directory for screenshots + the console dump on failure |
| `PROBE_CDP_PORT` | 9333 | DevTools port for the eyestruct eye adapter |
| `PROBE_HEADED` | unset (headless) | set to `1` to launch a real window instead of headless |

## What PASS means

`probe_agent_wire.js` reaches `in_world` through the in-page agent wire and
proves locomotion by STATE TRANSITION: no input -> still, forward -> moving,
stop -> still. No `see` claim is made here; use the door's `see` verb (or
`play.mjs shot`) for pixels.

To browse the export by hand, use the Vite dev or preview server
(`npm run dev` / `npm run preview`), which serves `/game/` with the COOP/COEP
headers the threaded build needs. For a native rendered run use
`sh scripts/play_native.sh 1280 720`.

## Bootstrapping the rig on a bare image

A fresh cloud sandbox has no browser, no `glib`, and no export templates, so
every probe fails with `exitCode=127` until the eye exists. This is the recipe
that works with **no root** (measured 2026-12-02, Ubuntu 24.04):

```sh
# 1. The rig itself (installs into this directory).
npm install --prefix scripts/web_probe
node scripts/web_probe/node_modules/playwright-core/cli.js install chromium

# 2. The 20 system libraries chromium is linked against. `ldd` on the
#    headless shell names them; resolve the closure and unpack it to a prefix.
B=~/.cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell
ldd "$B" | grep 'not found'
mkdir -p /tmp/al/partial /tmp/ac/archives/partial /tmp/debs /tmp/chromelibs
apt-get -o Dir::State::lists=/tmp/al -o Dir::Cache=/tmp/ac update
ALL=$(apt-cache -o Dir::State::lists=/tmp/al depends --recurse \
  --no-recommends --no-suggests --no-conflicts --no-breaks \
  --no-replaces --no-enhances \
  libx11-6 libxcomposite1 libxdamage1 libxext6 libxfixes3 libxrandr2 \
  libasound2t64 libatk1.0-0t64 libatk-bridge2.0-0t64 libatspi2.0-0t64 \
  libdbus-1-3 libgbm1 libglib2.0-0t64 libnspr4 libnss3 libxcb1 libxkbcommon0 \
  | awk '/^[a-zA-Z0-9][^ ]*$/ {print $1}' | sort -u)
(cd /tmp/debs && apt-get -o Dir::State::lists=/tmp/al -o Dir::Cache=/tmp/ac \
  download $ALL)
for d in /tmp/debs/*.deb; do dpkg -x "$d" /tmp/chromelibs; done
export LD_LIBRARY_PATH=/tmp/chromelibs/usr/lib/x86_64-linux-gnu
"$B" --version          # Google Chrome for Testing ...
```

`/tmp` does not survive a session: redo steps 1-2 (about 90 s) rather than
trusting a stale prefix. `PROBE_CHROME` can point at any chrome that already
runs.

A **local** target also needs `web/game.pck`, which is gitignored and fetched
from R2 at runtime by the deployed site. Build it from the tree under test:

```sh
# 1.28 GB, once per machine -- the web export templates for the pinned engine.
curl -sL -o /tmp/et.tpz \
  https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz
mkdir -p /tmp/etx && (cd /tmp/etx && unzip -oq /tmp/et.tpz)
mkdir -p ~/.local/share/godot/export_templates/4.7.2.stable
cp /tmp/etx/templates/* ~/.local/share/godot/export_templates/4.7.2.stable/

# 2. Pack and play. `pack_web.sh` also rewrites the tracked web/game.pck.hash;
#    revert that when the pack was only for your eyes (`git checkout -- web/game.pck.hash`).
sh scripts/pack_web.sh
node scripts/agent_play/play.mjs start
node scripts/agent_play/play.mjs act "Start playing"
```

That pck renders what THIS tree builds, which is the point: a screenshot of
`web/game.pck` from R2 shows the deployed build, not the branch in front of
you.
