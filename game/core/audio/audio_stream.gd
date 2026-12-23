## AudioStreamLaw -- the web audio streaming law (#336).
##
## The WAVs are excluded from the web pack and fetched from /game/audio
## (functions/game/audio.js -> R2). This class owns the two pure halves a test
## can prove without booting an autoload: the URL a path streams as, and the
## decode of the served bytes. AudioService is the only consumer; it keeps the
## tables and the fetch.
extends RefCounted
class_name AudioStreamLaw

const WEB_AUDIO_URL := "/game/audio?s=%s"
const AUDIO_ROOT := "res://audio/"


## A res://audio path -> the served URL. res://audio/ambience/wind_loop.wav
## becomes /game/audio?s=ambience/wind_loop.
static func web_url_for(path: String) -> String:
	return WEB_AUDIO_URL % relative_name(path)


## The relative name the Function validates: no res://audio/ prefix, no .wav.
static func relative_name(path: String) -> String:
	return path.trim_prefix(AUDIO_ROOT).trim_suffix(".wav")


## Decode served WAV bytes into a runtime stream, or null on garbage. The same
## path a web client drives, headless.
static func decode_wav(bytes: PackedByteArray) -> AudioStreamWAV:
	if bytes == null or bytes.is_empty():
		return null
	return AudioStreamWAV.load_from_buffer(bytes)
