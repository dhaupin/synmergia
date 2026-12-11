# Synmergia Web Client (engine shell)

This directory holds the **raw game client**: the hand-maintained
engine shell (`index.html`, `game.js`), the engine binary
(`game.wasm`), workers, and the packed content (`game.pck` +
`game.pck.hash`). It is NOT a standalone site — it is the frame that
src/ (the website) loads.

## Serving law: `/game/` on the single domain

The raw client is served at **`/game/`** on the same origin as the
site (single-domain law — one domain, zero cross-origin COOP/COEP
friction for SharedArrayBuffer threads):

- **Dev/preview:** `vite.config.ts` (`serveGodotWeb`) serves this
  directory at `/game/` (and keeps the legacy `/web/` path working as
  an alias for old bookmarks — do not link to it from new code).
- **Production (Cloudflare Pages / Freebuff hosting):** the Vite build
  copies this directory to `dist/game/`; the host serves it as files.
- **External ports (itch.io etc.):** upload the contents of
  `dist/game/` (equivalently this directory) as the game package.

New code must link `/game/index.html`, never `/web/index.html`.

## Pack freshness

`web-ci.yml` re-exports `game.pck` on every push to main, uploads it to
R2, and commits only `game.pck.hash`. The shell fetches that hash
(no-store) and loads `game.pck?v=<hash>` — one immutable cache entry per
content build. CI also bakes `application/config/build_hash` into the
pack so the in-game truth line can prove which content commit runs.

## What is tracked, and what is not

Two delivery paths, and they are not the same one:

- **Pages bundle (from git).** `index.html`, `config.js`, `style.css`,
  `icon.svg`, the `shared/` scripts, `game.pck.hash`, and the engine
  shell `game.js` + `game.png` + the two audio worklets are TRACKED. The
  site build copies them from the checkout into `dist/game/`, so a
  `.gitignore` rule over one of them is a dead `/game/` page.
- **R2 (streamed by a Pages Function).** `game.wasm` (>25 MiB per-file
  cap) and `game.pck` (content, changed on every push) stay out of git
  and are served by `functions/game/game.wasm.js` / `game.pck.js`.

`python3 scripts/check_web_shell.py` is the gate: it fails on a missing
or untracked shell file, on a tracked R2 file, and on a `game.js` that
does not define `window.Engine`. `web-ci.yml` runs it before the pack
export. `web-ci.yml` also warns when a full export's `game.js` differs
from the tracked one -- copy that file in and commit it.

## Config (`config.js`)

`config.js` is the deploy config: it must load BEFORE `game.js`, and the
engine reads it once at boot. `agent: true` opts the in-page agent lane in
(`window.SynmergiaAgent`: observe / act / events, all by stable handle, all
through the same verbs a keypress takes). It is fail-closed on purpose -
`agent_driver.gd` requires exactly `true`, so a missing or false flag leaves
the driver off. The native door has its own switch: `SYN_AGENT=1`.

## Editing the shell

`index.html` is hand-maintained (progress bar, permission-note
explainer, watchdog, per-file loader labels). A stock Godot export
would clobber it — the CI full-export path deliberately writes to
`builds/web-shell/`. The loader (`game.js`, tracked) and the engine binary
(`game.wasm`, from R2) only change on a deliberate Godot export bump; when
they do, copy the new `game.js` here from `builds/web-shell/` and commit it.
