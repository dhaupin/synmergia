# T0G37D-SYN-Q3HVW -- one seam-gap line per bucket, not per frame

## How it was found

Not by reading: the gate itself died. `--set smoke --set net` reported

```
[runner] 0 passed, 87 failed
environment: line 17: File size limit exceeded ... --script "${RES_PATH}" > "/tmp/syn_${slug}.log"
```

87 failures with no test running means the BOOTS were dying, and the runner's
`ulimit -f 262144` was the killer. The engine's own log directory told the rest:

```
289M godot.log
287M godot2027-01-02T11.47.54.log
256M godot2027-01-02T11.44.00.log   (three more at the cap)
```

Every boot appends to `user://logs/godot.log`; once that file passed the 256 MB
file-size limit, each boot died with SIGXFSZ before printing one line.

## The defect

`ZoneManager._record_seam_gap` runs every seamless physics pass and promises
"log once per zone/refusal/10 m bucket". The key was

```
"%s|%s|%d" % [zone, refusal, int(at.length() / 10.0)]
```

and `refusal` is a FORMATTED MESSAGE that embeds the live position and both
distances. A body that moves one centimetre changes the text -> new key -> a new
WARN. The 10 m bucket never changed; the message did. Measured tail:

```
WARN ZoneManager: no zone region holds (-1061.363, 2663.051, 5921.316): nearest other seat ... 2137.7 m away
WARN ZoneManager: no zone region holds (-1061.351, 2663.022, 5921.292): nearest other seat ... 2137.7 m away
... sixty per second, per body
```

## The fix

The gap resolution now carries a stable `kind` (`adopted`, `keeps_own_zone`,
`no_planar_fallback`, `beyond_reach`, `seat_refuses_body`) and the key is
`zone|kind|bucket`. The message keeps every number for the line that IS written.
One line per zone, per reason, per 10 m.

## The gate

`test_seam_gap_log_rate` (`[net]`), four checks:

- L1 a body that moves 1 cm inside a bucket stays quiet (fails-first: the old
  key carries the live message, verbatim in the failure line);
- L2 a new 10 m bucket speaks (the dedupe is a rate, not a mute);
- L3 a different KIND speaks at the same spot (a real change is not swallowed);
- L4 the key is `zone|kind|bucket` with no distance in it.

Negative control, measured with the old key restored: `4 checks, 2 failed`
(L1 and L4).

## The live receipt

Same `--set smoke --set net` run after the fix: 87 passed, 1 failed (the audit
ceiling, re-pinned to 131,556), and the engine log directory now holds 15-28 KB
per boot instead of 289 MB.
