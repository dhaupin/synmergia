## Inert NotificationService replacement for the production mesh-shard boot
## profile (T157-SYN-ZPJ83). The real AppFirewall autoload is kept in the
## profile and calls NotificationService.notify() on ban / block / admin-alert
## paths. This stub keeps that interface present without booting the client
## notification UI and dispatcher, and returns false because nothing is shown.
extends Node


func notify(
	_kind: int,
	_message: String,
	_source_service: String,
	_dedupe_key: String = "",
	_data: Dictionary = {},
	_recipient: String = ""
) -> bool:
	return false


func send_event(_context: Variant) -> bool:
	return false
