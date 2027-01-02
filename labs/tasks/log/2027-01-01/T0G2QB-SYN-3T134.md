# T0G2QB-SYN-3T134 -- the closure leg prints where its lines came from

`test_autoload_audit` was RED on cairn when this round started: the autoload
preload closure measured 129,811 against a 129,800 ceiling. The ceiling was set
on #549's own branch (129,728 measured over the cairn of that moment) and then
#549 AND the staging merge landed, so two stacks arrived after the measurement.
A clean `origin/cairn` checkout in a worktree reproduces the same 129,811, and
this round's wing work adds ZERO closure lines -- the number is identical with
and without it.

Cairn's #557 (data-r19) had already raised the ceiling to 129,850 by the time
this branch merged it, so the constant here is THEIRS and my raise is dropped.
Taking theirs is the honest resolution: a second raise on top of a measured one
is how a ratchet goes slack. What this round adds is the receipt a raise needs --
the leg now prints the ten heaviest files in the closure, so a future raise
names where its lines came from instead of absorbing an unnamed eleven.

That list is service and world code: `terrain_gen` 4,780, `housing_service`
3,186, `zone_manager` 2,728, `a11y_service` 2,445, `chat_service` 2,347,
`agent_driver` 2,338, `network_manager` 2,108, `targeting_manager` 1,973,
`data_service` 1,947, `quest_service` 1,826. No UI screen is in it and
`AUTOLOAD_CLOSURE_BANNED` is clean.
