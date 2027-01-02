# T0G2SV-SYN-AY1Y3 -- the eight repo skills move where a loader reads them

The eight how-to packets (`art-tooling`, `biome`, `icons`, `images`, `models`,
`props`, `skins`, `terrain`) sat in `skills/<name>/SKILL.md`, which no agent
runtime reads, so every one of them was invisible unless a human pasted it into
a chat. `git mv` moved all eight to `.agents/skills/<name>/SKILL.md` -- the path
OpenHands loads repo skills from (older builds read `.openhands/skills/`). A
symlink was never an option: the loader skips a skill path that resolves through
one, so a link would have left all eight invisible while looking wired.
`skills/README.md` stays as the index and points at the new path; every path
mention in `AGENTS.md`, the skills themselves and `labs/art-tooling.md` moved
with them. A running conversation keeps the copy it booted with, so the move
reaches an agent when a NEW conversation starts.

**All eight heads were invalid YAML.** Each `description` held a bare `": "`
(`description: Art tooling for Synmergia: ...`), a mapping value inside a plain
scalar, so a strict parser refuses the document and a loader registers nothing.
Moving the folders into a loaded path would have changed nothing visible. Every
value is quoted now, `name` equals its folder, and `scripts/check_skills.py` is
the gate: it is a step in `docs-ci.yml`, needs no dependency, and fails an
unquoted head, a missing key, a duplicate key or a `name`/folder mismatch.
Negative control proven: unquoting `terrain`'s description reds it 7/8, and the
quoted tree is 8/8.

**The image steps now name a tool the host actually has.** `art-tooling` sec 1
described only Freebuff's `generate_image` / `cloud_image_link`, so an OpenHands
lane had no door and no honest way to report that. It opens with the host table
now: Freebuff uses the built-in keyless tool; OpenHands has none and uses
inference.sh `belt` -- `belt login` (browser approval, or `belt login --code
<code>` from the printed claim code), or `printf %s "$KEY" | belt login
--key-stdin`, or `INFERENCE_API_KEY` in the environment, which every belt
command reads. Image apps: `belt app run openai/gpt-image-2-6-flare --input
'{"prompt": "..."}'` and `falai/flux-dev-lora`; `belt app sample <app>` prints
an app's own input shape and `belt app list --category image` finds another.
The section states the failure plainly: with `belt` missing or unauthenticated
every image step is BLOCKED, no file is written, there is no keyless fallback,
a placeholder is not a substitute and a render is not claimed. No key goes in
the repo, a brief, a commit message or a PR body. `images` and `icons` point at
that section instead of assuming the Freebuff tool.

**Repaired: cairn's day indexes carried conflict markers.** The #559 merge
resolution appended two round sections into the GENERATED day indexes
(`labs/tasks/log/2027-01-01.md`, `2027-01-02.md`), so literal `<<<<<<<` lines
shipped. The rounds are written as round files now
(`2027-01-01/T0G2N3-SYN-FR5VD.md`, `2027-01-01/T0G2QB-SYN-3T134.md` and this
one) and
`python3 scripts/tasks_log.py index --all` regenerates the indexes from them;
no marker is left under `labs/tasks`.
