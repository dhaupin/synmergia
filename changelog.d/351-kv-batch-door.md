### Changed

- **A multi-key save is one wire call (#351, T069-SYN-96MXM).**
  `DictStore.save_batch(entries)` is the write half of the batch door
  `load_prefix` already had: every value encoded exactly as `set_value` encodes
  it, one `set_many`. `CoordinatorService._persist_state` wrote five keys per
  event (3.92 ms) and now writes one frame (0.99 ms), and `_load_state` reads
  the prefix in one call. `set_batch` is not that door -- it stores only
  non-empty Dictionaries and erases scalars -- and the new test pins that as a
  negative control.

### Fixed

- **The HLC logical clock survived a reboot (#351, T069-SYN-96MXM).** The KV
  envelope is JSON, so a stored `int` reads back as a float and
  `if hlc_data is int:` in `CoordinatorService._load_state` never matched: the
  clock restarted at 0 on every boot. It now coerces with `int(...)`, pinned by
  `test_dict_store_load_all` leg `an_int_reads_back_as_a_float`.
- **The mycelium bridge's Rust lanes are documented as opt-in (#351).** A built
  `mycelium_core` is not installed by default, so a bridge started from a plain
  checkout silently runs the pure-Python codec, scan and WAL encoder.
  `srv/mycelium-bridge/README.md` now carries the build + `PYTHONPATH` recipe,
  the four `MYCELIUM_NATIVE` modes, and the measured receipt per lane (WAL
  `encode_record` 3.5x, `put_many` 1.9x, 1.10x through the bridge's HTTP door).
