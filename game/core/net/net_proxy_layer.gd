## net_proxy_layer.gd -- the client's book of proxy bodies.
##
## One node owns every presented remote body: `sync()` with the last snapshot
## creates a proxy for a new agent id, feeds an existing one, snaps a proxy the
## first time it is seen (so it never slides in from the origin) and frees a
## body whose id leaves the snapshot. A layer with no snapshot holds no bodies,
## so a session that closes leaves nothing standing in the world.
extends Node3D
class_name NetProxyLayer

var _proxies: Dictionary = {}


func proxy_count() -> int:
	return _proxies.size()


func proxy_ids() -> Array:
	var ids: Array = _proxies.keys()
	ids.sort()
	return ids


func proxy_for(entity_id: String) -> NetProxy:
	return _proxies.get(entity_id)


## Where the presented body actually stands (the smoothed position, not the
## target) -- what a player would see this frame.
func agent_position(entity_id: String) -> Vector3:
	var proxy: NetProxy = _proxies.get(entity_id)
	return proxy.position if proxy != null else Vector3.ZERO


## Take a snapshot: {entity_id: {p: Vector3, y: float}} plus its tick. `skip_id`
## is the body this side OWNS: it is corrected by its owner, never presented as
## a proxy, so a client cannot draw its own body twice.
func sync(agents: Dictionary, tick: int, delta: float, skip_id: String = "") -> void:
	var own: String = skip_id.strip_edges()
	var seen: Dictionary = {}
	for raw_id in agents.keys():
		var id: String = str(raw_id)
		if not own.is_empty() and id == own:
			continue
		var rec: Variant = agents[raw_id]
		if not (rec is Dictionary):
			continue
		seen[id] = true
		var p: Vector3 = rec.get("p", Vector3.ZERO)
		var y: float = float(rec.get("y", 0.0))
		var proxy: NetProxy = _proxies.get(id)
		if proxy == null:
			proxy = NetProxy.new(id)
			add_child(proxy)
			_proxies[id] = proxy
			proxy.apply(p, y, tick)
			proxy.snap()
			continue
		proxy.apply(p, y, tick)
	for id in _proxies.keys():
		if seen.has(id):
			continue
		var gone: NetProxy = _proxies[id]
		_proxies.erase(id)
		if is_instance_valid(gone):
			gone.queue_free()
	for id in _proxies.keys():
		_proxies[id].advance(delta)


func clear_all() -> void:
	for id in _proxies.keys():
		var proxy: NetProxy = _proxies[id]
		if is_instance_valid(proxy):
			proxy.queue_free()
	_proxies.clear()
