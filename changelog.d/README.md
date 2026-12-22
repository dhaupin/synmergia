# changelog.d -- one file per change (no merge conflicts)

`CHANGELOG.md` has ONE append point, so two PRs that both add a bullet edit the
same lines and the second comes back `CONFLICTING` the moment the first merges
(and no merge driver helps -- GitHub's server-side merge ignores `.gitattributes`,
probed in #343). So an entry is a FILE here, not a bullet: adding a different
file is the one merge git never argues about.

## Add an entry

Create `changelog.d/<pr>-<slug>.md` (e.g. `342-terrain-streaming.md`) holding a
category heading and its bullet(s):

```markdown
### Added

- **Terrain streams from R2 on web (#342).** ...
```

Categories: `Added`, `Changed`, `Fixed`, `Removed`, `Deprecated`, `Security`.
Keep the file short -- the long narrative belongs in `labs/AGENTS_LOG.md`.

## Fold at release / promote

```bash
python3 scripts/fold_changelog.py
```

It groups every fragment by category, prepends the block under `## Unreleased`
in `CHANGELOG.md` (newest filename first), and deletes the folded fragments.
Idempotent: with no fragments it does nothing.

Do NOT hand-edit `CHANGELOG.md` for a normal change -- add a fragment instead.
`Unreleased` in `CHANGELOG.md` is the fold target; a dated release section is
cut from it at promote time.
