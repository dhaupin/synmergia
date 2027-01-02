# T0G2TQ-SYN-MY165 -- BOARD: a claim is checked against open PRs and only counts once it is pushed

Two rows were taken twice in one afternoon, both while this lane read them as
`todo` on cairn: `T172-SYN-G1C90` (the Security lane had it in #560) and
`T0G2M0-SYN-NV43D` (Experiences had it in #555, now merged). The board never saw
either claim because neither lane had pushed it yet, so the row was a cache of a
fact that had already changed.

So a claim has THREE signals, and the board only carries one of them:

- the row's status on `cairn` -- what every lane reads, and the slowest;
- a REMOTE BRANCH named with the key -- the claim that was pushed;
- an OPEN PR naming the key in its title, head branch or body -- the claim that
  became work.

`scripts/task_claim.sh` reads all three, and then produces them:

```bash
sh scripts/task_claim.sh check <KEY>     # exit 1 + what it found, if anything
sh scripts/task_claim.sh claim <KEY> --owner SYN-openhands --branch <slug>
```

`claim` runs the check, then claim + index + tasks-gate + commit + push in one
call, so the board on cairn says who is on the row before the first edit and a
failed push says "the claim is local only" by name instead of looking like a
claim.

**The check earned its keep on the first run.** `T173-SYN-K7M2X` -- the row this
lane was about to take next -- is already held by
`ux/T173-SYN-K7M2X-first-ten-minutes`, a branch with no PR yet: exactly the shape
that fooled this lane twice, caught in one command. That is the receipt, and it
is the one a rule alone would not have produced.

The two rules are in `AGENTS.md` beside the claim rule (now six: 3 is "look for
the other lane", 4 is "a claim only counts once it is pushed"). The claim for
THIS row was made through the script, so the board row, the branch and the
commit agree by construction.

`T0G2M0-SYN-NV43D` needs no release: #555 is merged on cairn and the row is
`done` there (`f89f3b9c`). The claim this lane made was local only, so the board
never saw it -- which is the same defect, seen from the other side.
