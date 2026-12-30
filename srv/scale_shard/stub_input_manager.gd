## Inert autoload stub for the minimal scale shard/coordinator project
## (T151-SYN-16B6T). NetworkManager.gd names InputManager only when a client
## sends an "input" message; the scale transport path never sends one, so the
## real client input manager (and its UI dependencies) is not loaded here.
extends Node


func handle_client_input(_peer_id: int, _data: Dictionary) -> void:
	pass
