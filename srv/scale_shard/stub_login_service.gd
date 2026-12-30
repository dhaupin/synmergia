## Inert autoload stub for the minimal scale shard/coordinator project
## (T151-SYN-16B6T). NetworkManager.gd connects to LoginService.seed_receipt_ready
## on start_server and names LoginService only on character select; the scale
## shard never selects a character, so the real login service (and its account
## and persistence dependencies) is not loaded here.
extends Node

signal seed_receipt_ready(character_id: String, receipt: Resource)


func on_character_selected(_character_id: String, _peer_id: int) -> Resource:
	return null
