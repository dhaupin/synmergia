extends SceneTree
func _initialize() -> void:
	var g = load("res://data/gateways/ankh_village_shrine.tres")
	print("  script=", g.get_script().resource_path)
	print("  in:", "is_anchor" in g)
	print("  get:", g.get("is_anchor"))
	print("  prop:", g.is_anchor)
	var ds = root.get_node_or_null("DataService")
	var g2 = ds.get_gateway("ankh_village_shrine")
	print("  ds.get_anchor:", g2.get("is_anchor"), " same=", g2 == g)
	quit(0)
