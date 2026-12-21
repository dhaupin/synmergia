### Added

- **Audio streams from R2 on web (#336).** The 20 WAVs (~3.1 MB) are excluded
  from the web pack and fetched on demand from `/game/audio`
  (`functions/game/audio.js` -> R2 -> bundled `dist/game/audio` fallback),
  mirroring the terrain path (#342). `AudioStreamLaw` owns the URL and the WAV
  decode; `AudioService` keeps the tables and the fetch. Native still loads
  synchronously, so the desktop build is unchanged. A `play()` before a fetch
  lands is a by-name miss, never a crash. `test_audio_stream` pins the URL, the
  decode, every referenced name against the Function's allow-list, and the
  preset split; `test_export_texture_quality` now asserts audio is excluded on
  Web and kept on native.
