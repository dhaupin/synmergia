### Added

- **Actor models stream from R2 on web (#336).** The player/enemy/NPC GLBs
  (~3.5 MB) are excluded from both Web presets and fetched on demand from
  `/game/models` (`functions/game/models.js` -> R2 -> bundled
  `dist/game/models` fallback), completing the streaming bill beside terrain
  (#342) and audio (#336). `ModelStreamLaw` owns the URL and the
  `GLTFDocument` -> `PackedScene` decode; `ModelStreamService` owns the cache
  and the fetch. Native still loads synchronously, so the desktop build is
  unchanged. A body that mounts before its bytes arrive keeps its placeholder
  and retries (`model_ready` for NPCs/enemies, the identity timer for the
  hero); a failed fetch is a silent miss, never a crash. Gear and markers stay
  packed because both mount synchronously. `test_model_stream` pins the URL,
  the real-byte decode (skeleton + `idle`/`walk` survive pack/instantiate),
  every actor record against the Function's allow-list, and the preset split;
  `test_export_texture_quality` now asserts models are excluded on Web and
  kept on native.
