## Inert autoload stub for the minimal scale shard/coordinator project
## (T151-SYN-16B6T). The scale shard drives its own 20 Hz tick through
## mesh_shard.gd; NetworkManager.gd only calls these three TickService hooks on
## peer admit/leave and full-scope sync, so the real tick service (and the
## world services it would boot) is not loaded here.
extends Node


func register_client(_peer_id: int) -> void:
	pass


func unregister_client(_peer_id: int) -> void:
	pass


func send_full_scope_sync(_peer_id: int) -> void:
	pass
