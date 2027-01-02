## Inert AppFirewall replacement for the minimal scale shard/coordinator
## project (T151-SYN-16B6T). The real AppFirewall preloads the policy rules
## engine and ScopeEngine (and needs the full project's class cache); none of
## that policy code runs on the scale transport path. This stub keeps the
## NetworkManager firewall interface and the harness's per-IP cap lift
## (configure(-1, -1, cap + 16)) working while allowing every loopback peer.
extends Node


func configure(block_duration: int = -1, max_failed_attempts: int = -1, max_connections_per_ip: int = -1) -> void:
	_block_duration = block_duration
	_max_attempts = max_failed_attempts
	_max_connections = max_connections_per_ip


func can_connect(_ip: String) -> Dictionary:
	return {"allowed": true, "reason": ""}


func register_connection(_player_id: String, _ip: String) -> void:
	pass


func unregister_connection(_player_id: String) -> void:
	pass


func is_banned(_player_id: String) -> bool:
	return false


## NetworkManager refuses to start a server whose firewall has no
## readiness door (T162-SYN-8KHHK). This profile runs the transport path
## only -- no ban ledger, no bans, every peer loopback -- so it answers the
## door with "no refusal" and says so here rather than leaving the method
## absent. The production shard profile keeps the REAL AppFirewall, where
## this door reads the named ledger (scripts/check_mesh_prod_profile.py
## pins that split).
func ledger_refusal() -> String:
	return ""


func bind_player_ip(_player_id: String, _ip: String) -> void:
	pass


func issue_ban(_player_id: String, _reason: String, _banned_by: String = "system", _duration_seconds: int = -1) -> void:
	pass


func block_ip(_ip: String, _reason: String, _duration: int = -1) -> void:
	pass


func flag_ip(_ip: String, _flag_type: String, _count: int = 1) -> void:
	pass


func track_failed_attempt(_ip: String, _attempt_type: String = "login") -> bool:
	return false


var _block_duration: int = 300
var _max_attempts: int = 5
var _max_connections: int = 3
