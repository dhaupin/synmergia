## Inert autoload stub for the minimal scale shard/coordinator project
## (T151-SYN-16B6T). NetworkManager.gd names ChatService only when a client
## sends a "chat" message; the scale transport path never sends one, so the
## real chat service (and its UI/command dependencies) is not loaded here.
extends Node


func send_message(_sender_id: String, _channel: int, _text: String, _target_id: String = "") -> void:
	pass


func channel_by_name(_name: String) -> int:
	return -1
