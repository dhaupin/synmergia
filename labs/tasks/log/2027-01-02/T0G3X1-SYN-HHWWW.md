# T0G3X1-SYN-HHWWW -- leg E asked a question the loop could not answer

Found as the one red in T0G37C's dispatched gate (run 53355258524, group g4):
`test_room_party_clear` failed leg E on a fight that had really happened --

```
engage: boss HP 450/450 (tank basic tap); blow: tank HP 190 -> 145 in 0.0 sim s;
mend: true, tank HP 145 -> 190; burn: tank damage taken=41 ...
```

A blow landed (190 -> 145), the staged mend landed (145 -> 190), and the leg
still failed, so the false sub-condition was `engaged`.

## Why

Leg E stages the blow: the tank taps the boss (that tap is what engages its
brain), the brain swings, and the loop watches for the tank's HP to fall below
its pre-stage pool. The loop read engagement INSIDE the loop, before issuing
the tap:

```
while ...:
    await physics_frame
    blow_frames += 1
    if not engaged:
        engaged = _hp(boss) < boss_max   # read BEFORE the tap
        if not engaged:
            _try_basic(tank, boss)       # issued after the read
```

The tap's damage lands on a LATER frame than the call, so a boss swing that
ends the loop in its first frame or two -- the common case; the print shows
`0.0 sim s` -- leaves the tap's damage unobserved and `engaged` false. The
fight was engaged; the measurement was not.

## The fix

- Engagement is read every frame (`engaged = engaged or ...`) AND once more
  after the loop, because the tap's damage can land after the blow. The tap's
  TIMING is unchanged: an earlier cut moved it ahead of the loop, which engaged
  the boss sooner and cost the tank the HP leg F needs (g2 went red on leg F,
  tank dead at 22.5 sim s), so the minimal observation fix is the one kept.
- The leg's message now prints the boss's HP AT THE BLOW and `engaged=`, so the
  next red says which half failed instead of printing the pre-fight 450/450.

## Receipts

- Fixed code: `test_room_party_clear` PASS 3/3 locally (29-31 s), leg E reading
  `engage: boss HP 434/450 at the blow (tank basic tap, engaged=true); blow:
  tank HP 190 -> 114 in 0.0 sim s; mend: true`.
- **Negative control** (the law still gates): with both `_try_basic` calls in
  the staged block replaced by `pass`, the leg FAILS with the CI's exact shape
  -- `engage: boss HP 450/450 at the blow (tank basic tap, engaged=false);
  blow: tank HP 190 -> 149 in 0.0 sim s; mend: true` -- then the file was
  restored and re-run green.
- On T0G37C's branch (`security/T0G37C-SYN-K7P2M`) the test passes 1/1 and on
  cairn 1/1, so the PR's own diff was never implicated: this is a test that
  measured an ordering, and load only made the ordering more likely.

Gate: `--set instances` (the set g4 draws from) at JOBS=2, plus the PR's own
CI run.
