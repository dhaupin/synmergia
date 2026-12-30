## Inert autoload stub for the minimal scale shard/coordinator project
## (T151-SYN-16B6T). NetworkManager.gd names InteractionLayer only when a
## client sends an "action" message; the scale transport path never sends one,
## so the real interaction layer is not loaded here.
extends Node


func handle_client_action(_peer_id: int, _data: Dictionary) -> void:
	pass
