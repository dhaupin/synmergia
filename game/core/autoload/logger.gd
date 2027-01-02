## GameLog - Simple logging utility
## Provides colored console output and optional file logging
## Registered as the `GameLog` autoload.
extends Node

func _esc(text: String) -> String:
	return text.replace('[', '[lb]')

enum Level {
	DEBUG,
	INFO,
	WARN,
	ERROR
}

var _log_level: Level = Level.DEBUG
var _log_to_file: bool = false
var _log_file_path: String = "user://logs/game.log"
## The bounded sink (created lazily, see `_ensure_sink`).
var _sink: RefCounted = null

var level_names: Array[String] = ["DEBUG", "INFO", "WARN", "ERROR"]
var level_colors: Array[Color] = [
	Color.CORNFLOWER_BLUE,
	Color.GREEN,
	Color.YELLOW,
	Color.RED
]

func _ready() -> void:
	# Release builds log at INFO: DEBUG lines are dev/profiling telemetry, and
	# at scale (per-tick, per-entity) they are pure formatting + I/O churn with
	# no operational reader. A debug build keeps full visibility; a release
	# build can still opt in with set_log_level(GameLog.Level.DEBUG).
	if not OS.is_debug_build():
		_log_level = Level.INFO
	if _log_to_file:
		_init_log_file()

func _init_log_file() -> void:
	var log_dir := _log_file_path.get_base_dir()
	var dir := DirAccess.open(log_dir)
	if dir == null:
		DirAccess.make_dir_recursive_absolute(log_dir)

func _format_message(level: Level, message: String) -> String:
	var timestamp := Time.get_datetime_string_from_system()
	var level_str: String = level_names[level]
	return "[%s] [%s] %s" % [timestamp, level_str, message]

func log_message(level: Level, message: String) -> void:
	if level < _log_level:
		return

	var formatted := _format_message(level, message)
	var color: Color = level_colors[level]

	# Print to console with color
	if OS.is_debug_build():
		print_rich("[color=#%s]%s[/color]" % [color.to_html(), _esc(formatted)])
	else:
		print(formatted)

	# Write to file if enabled
	if _log_to_file:
		_write_to_file(formatted)

func debug(message: String) -> void:
	log_message(Level.DEBUG, message)

func info(message: String) -> void:
	log_message(Level.INFO, message)

func warn(message: String) -> void:
	log_message(Level.WARN, message)

func error(message: String) -> void:
	log_message(Level.ERROR, message)

## File logging goes through `LogSink`, loaded lazily so the boot path never
## pays for the budget. The limits are the authored record in
## `data/balance/log_budget.tres`, read through DataService when the file is
## switched on; a missing record leaves the schema defaults in place, and the
## sink then still bounds the flood (it just keeps the shipped numbers).
func _ensure_sink() -> RefCounted:
	if _sink != null:
		return _sink
	var script = load("res://core/services/log_sink.gd")
	if script == null:
		return null
	var record = null
	var ds := get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_log_budget"):
		record = ds.get_log_budget()
	_sink = script.new(_log_file_path.get_base_dir(), _log_file_path.get_file(), record)
	return _sink

func _write_to_file(message: String) -> void:
	var sink := _ensure_sink()
	if sink == null:
		return
	sink.offer("game", message)
	if sink.pending_count() >= int(sink.budget.flush_lines):
		sink.flush()

## What the sink has done: offered / written / dropped / pruned / on disk.
func get_sink_stats() -> Dictionary:
	if _sink == null:
		return {}
	return _sink.stats()

func flush_logs() -> int:
	if _sink == null:
		return 0
	return _sink.flush()

## Drop files past the age or the total-byte budget. The open file is never a
## candidate. Returns how many files went.
func prune_logs() -> int:
	if _sink == null:
		return 0
	return _sink.prune()

func close_log_file() -> void:
	if _sink != null:
		_sink.close()
		_sink = null

func set_log_level(level: Level) -> void:
	_log_level = level

func set_log_file(enabled: bool, path: String = "user://logs/game.log") -> void:
	if not enabled:
		close_log_file()
		_log_to_file = false
		return
	_log_file_path = path
	_log_to_file = true
	_init_log_file()
