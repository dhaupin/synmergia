# T0G2RP-SYN-7GJ4B -- the journey probe waits on the world, not on a clock

Cairn went red on two groups after the admin-model merge (`11ce3a67`):
`test_autoload_audit` (g5) and `play_full_flow` (g8).

The audit was a stale ratchet, not a wrong registration: the closure measured
129,811 against a 129,800 ceiling, and a diff of the closure against the commit
that set the ceiling showed **no new file and no banned UI screen** -- the +88
lines are `login_service` and `coordinator_service` from T0G2MM's session
handoff. The lane that owns the ratchet moved it to the measured number; this
branch's independent measurement agreed to the line, so it carries no audit
change.

`play_full_flow` was a wall-clock race, reproduced 4-of-4 with four journeys at
once (how a CI group runs): `world loaded via lobby play (globe)` and
`the journey entered the world from both flows (1 entry)`. The same stress on
the pre-merge parent failed 4-of-4 with the identical legs, so the race
predates the merge -- the merge is the run it reddened. Leg 1's world entry was
a fixed `t=7.5 s` schedule step and leg 2's was a 12 s `_await_scene`; the
globe boot from the lobby auto-play outlasts both when four games share four
cores.

Every wait is now on STATE with a ceiling: leg 1's world entry is a coroutine
(`_await_scene("GlobeWorld", 60)`), the Play press polls for the arm instead of
assuming it, and the leg-2 bounds (armed Play, lobby auto-play, world) are 30 s
/ 60 s / 60 s. No assertion moved -- the same 31 legs, the same two flows.
After: 4-of-4 concurrent journeys green, `31 passed, 0 failed` each.
