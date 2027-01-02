# T055 -- logging at scale: per-tick telemetry gate + release defaults to INFO

Lane: perf (logging). Booted the real game headless (agent door, main menu)
and measured the log: **428 per-tick DEBUG lines in ~30 s idle** (69 KB), all
from two TickService lines that format a Dictionary + call
Time.get_datetime_string_from_system() + print_rich EVERY tick (~5-20/s). That
is pure formatting + I/O churn that grows with uptime and server count.

Root cause: `GameLog._log_level` defaulted to DEBUG in EVERY build, so a
shipped release emitted all debug telemetry.

Shipped:
- `TickService.verbose_ticks` (default false, SYN_TICKS_VERBOSE=1 to enable):
  gates the two per-tick DEBUG lines. `tick_completed` already carries
  phase_timings for any profiler, so nothing is lost.
- `GameLog._ready`: a RELEASE build (`not OS.is_debug_build()`) logs at INFO;
  debug builds keep DEBUG. A release build can still opt in via
  set_log_level(DEBUG).
- Scanned all `GameLog.debug` for per-frame/tick placement: the only other hit
  is a side-queue DROP (exceptional, not per-tick).

Measured: 30 s idle boot log 69 KB / 496 lines / 428 tick lines -> 20 KB / 196
lines / ~1 tick line (debug build, verbose_ticks off). Frames still advancing
(1465). Parse 1373/0; smoke 19/0; test_tick_phase2_systems 24/0; n017 9/0.
