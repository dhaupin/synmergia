## playthrough_shop - the money loop: walk up to an NPC and open its action menu
## through the real interact action, buy and sell through the real shop panel,
## round-trip coin and goods through the vault, and open the banker's vault from
## the action menu. Every leg funds its own purse, so it runs alone.
extends "res://tests/support/playthrough_harness.gd"

func title() -> String:
	return "PLAYTHROUGH_SHOP"

func _stages(ctx: Dictionary) -> void:
	var inst: Node = ctx["inst"]
	var player = ctx["player"]
	var pid: String = ctx["pid"]
	var inv = ctx["inv"]
	var ds = ctx["ds"]

	await _stage_npc_menu(inst, player)
	await _stage_vendor_trade(player, inv, ds, pid)
	await _stage_vault(player, inv, pid)
	await _stage_bank_menu(player)

## Spawn a real vendor NPC beside the player, register it, and press E.
## Proves the walk-up-and-press interaction loop resolves and opens the menu.
func _stage_npc_menu(inst: Node, player) -> void:
	# Isolate the NPC-menu leg: the globe spawn plaza seats the village ankh
	# (and a concord stone), and the interact order resolves positional props
	# BEFORE the NPC menu -- the first E would bind the ankh, not open a menu.
	# Retire the prop groups and clear drops (the same isolation
	# test_globe_input_parity uses) so the press reaches the NPC.
	_retire_positional_props()
	var npc = load("res://core/entities/npc_entity.gd").new()
	npc.display_name = "Playthrough Vendor"
	npc.npc_data = load("res://data/npc/npc_village_elder.tres")
	npc.global_position = player.global_position + _forward(player) * 2.0
	inst.add_child(npc)
	await get_tree().process_frame
	_ok("vendor NPC spawned", npc.is_inside_tree())

	var es := get_tree().root.get_node_or_null("EntityService")
	var tm := get_tree().root.get_node_or_null("TargetingManager")
	if es and str(npc.get("entity_id")) == "":
		es.register_entity(npc)
	if tm and str(npc.get("entity_id")) != "":
		tm.register_targetable(str(npc.get("entity_id")), "npc", npc,
			npc.display_name, npc.global_position, npc.entity_type)
	await get_tree().process_frame

	_key(KEY_E)
	await _settle(0.6)
	# The player owns its own ActionMenu (player._show_npc_context_menu); the
	# HUD also ships one, so read the player's reference, not find_child.
	var menu = player.get("_action_menu")
	var npc_id := str(npc.get("entity_id"))
	var menu_open: bool = menu != null and menu.visible
	_ok("E opened the NPC action menu", menu_open,
		"(menu=%s visible=%s target=%s npc=%s)" % [str(menu),
			str(menu.visible) if menu else "n/a",
			str(menu.get("_target_id")) if menu else "n/a", npc_id])
	if menu != null:
		# E targets the NEAREST interactable NPC, which may be a scene-placed
		# NPC rather than the one spawned here -- the law under test is that the
		# press resolved a live NPC and populated the menu, not which one.
		_ok("the menu was populated with a real target",
			str(menu.get("_target_id")) != "")
	await _shot("playthrough_4_npc_menu")

## Stage 9: buy and sell through the real shop panel. Opens the merchant's
## vendor offering exactly as the action menu does (ShopUI.open_for_offering),
## then drives the panel's own Buy/Sell buttons -- the shop only ever reached
## by hand is the last unproven money loop. Asserts both purses move and the
## item crosses the counter.
func _stage_vendor_trade(player, inv, ds, pid: String) -> void:
	var merchant = load("res://data/npc/npc_merchant_general.tres")
	_ok("merchant data loaded", merchant != null)
	if merchant == null or ds == null:
		return
	var offering = merchant.get_vendor_offering()
	_ok("merchant has a vendor offering", offering != null)
	if offering == null:
		return

	# Fund the purse so affordability never masks the transaction under test.
	# The shelf can list round-trip wares far above the old 500 gold stake
	# (measured: the first buyback ware costs 700).
	inv.add_gold(100_000)
	var gold_before: int = inv.get_gold()

	ShopUI.open_for_offering(pid, offering, merchant, player.global_position + _forward(player) * 2.0)
	await _settle(0.3)
	var shop = ShopUI.singleton()
	_ok("shop panel opened", shop != null and shop.visible)
	if shop == null:
		return

	shop._current_tab = shop.Tab.BUY
	shop._refresh_grid()
	var catalog: Array = shop.get("_catalog")
	_ok("shop catalog has buyable stock", catalog.size() > 0, "(%d entries)" % catalog.size())
	if catalog.is_empty():
		ShopUI.close_shop()
		return

	# Pick a stock entry the vendor will also buy back (its category is in the
	# offering's buy_categories) AND that this hero is allowed to buy: the
	# highest-tier wares are level/class locked and cannot round-trip.
	var buy_index := -1
	for i in range(catalog.size()):
		var it: Resource = catalog[i].get("item")
		if it != null and offering.buy_categories.has(it.item_category) \
				and str(catalog[i].get("refusal", "")) == "":
			buy_index = i
			break
	_ok("the store stocks something it also buys and the hero can buy", buy_index >= 0)
	if buy_index < 0:
		ShopUI.close_shop()
		return

	var buy_item: Resource = catalog[buy_index].get("item")
	var buy_id: String = str(buy_item.id) if buy_item != null else ""
	var buy_price: int = int(catalog[buy_index].get("price", 0))
	shop._selected_index = buy_index
	shop._selected_type = shop.Tab.BUY
	shop._on_buy_pressed()
	await _settle(0.2)
	var gold_after_buy: int = inv.get_gold()
	_ok("buy debited the purse by the quoted price",
		gold_after_buy == gold_before - buy_price,
		"(%d -> %d, price %d, item %s)" % [gold_before, gold_after_buy, buy_price, buy_id])
	_ok("buy landed the item in the bag", inv.find_item(buy_id) >= 0, "(%s)" % buy_id)

	# Sell it back: the catalog came from the vendor's buy_categories, so the
	# counter round-trips. VendorService is not an autoload -- resolve its
	# singleton through a runtime load (same script resource ShopUI preloads,
	# so the static _instance is shared).
	var svc = load("res://core/services/vendor_service.gd").singleton()
	shop._current_tab = shop.Tab.SELL
	# The sellable list is a snapshot taken at open time; buying changed the bag,
	# so re-query it (the panel's own reload leg) before reading it back.
	shop._load_sellable()
	shop._refresh_grid()
	var sellable: Array = shop.get("_sellable")
	var found := -1
	for i in range(sellable.size()):
		if str(sellable[i].get("item").id) == buy_id:
			found = i
			break
	_ok("the bought item appears in the vendor's sellable list", found >= 0)
	if found >= 0:
		var sell_price: int = int(sellable[found].get("price", 0))
		shop._selected_index = found
		shop._selected_type = shop.Tab.SELL
		shop._on_sell_pressed()
		await _settle(0.2)
		var gold_after_sell: int = inv.get_gold()
		_ok("sell credited the purse by the quoted price",
			gold_after_sell == gold_after_buy + sell_price,
			"(%d -> %d, price %d)" % [gold_after_buy, gold_after_sell, sell_price])
		_ok("sell removed the item from the bag", inv.find_item(buy_id) < 0, "(%s)" % buy_id)
		_ok("the vendor buys for no more than it sells (spread holds)", sell_price <= buy_price,
			"(buy %d, sell %d)" % [buy_price, sell_price])
		if svc != null:
			var buyback: Array = svc.get_buyback(pid)
			_ok("the sale entered the vendor buyback ledger", buyback.size() > 0,
				"(%d entries)" % buyback.size())
	await _shot("playthrough_5_shop")
	ShopUI.close_shop()

## Stage 10: the vault takes and returns coin and goods. Drives the real
## VaultService legs (deposit/withdraw gold + item) -- the seam whose gold
## helper (InventoryService.modify_gold) was missing for its whole life.
func _stage_vault(player, inv, pid: String) -> void:
	var vault = get_tree().root.get_node_or_null("VaultService")
	_ok("VaultService up", vault != null)
	if vault == null:
		return
	var personal: int = vault.VaultType.PERSONAL

	# Gold round-trip: this is the leg that died on the missing modify_gold.
	inv.add_gold(100)
	var gold_before: int = inv.get_gold()
	var deposit_ok: bool = vault.deposit_gold(pid, personal, 40)
	await get_tree().process_frame
	var gold_after_dep: int = inv.get_gold()
	_ok("vault gold deposit succeeded", deposit_ok, "(purse %d -> %d)" % [gold_before, gold_after_dep])
	_ok("deposit debited exactly the amount", gold_after_dep == gold_before - 40,
		"(%d -> %d, expected %d)" % [gold_before, gold_after_dep, gold_before - 40])
	var vdata: Dictionary = vault.open_vault(pid, personal)
	_ok("the vault now holds the coin", int(vdata.get("gold", 0)) == 40,
		"(vault gold %d)" % int(vdata.get("gold", 0)))
	var withdraw_ok: bool = vault.withdraw_gold(pid, personal, 40)
	await get_tree().process_frame
	_ok("vault gold withdrawal succeeded", withdraw_ok)
	_ok("withdraw restored the purse", inv.get_gold() == gold_before,
		"(gold %d, expected %d)" % [inv.get_gold(), gold_before])

	# Item round-trip: deposit a real resource, withdraw it back by slot.
	var ore = ds_get_item("res_iron_ore")
	if ore != null:
		var item_dict := {
			"id": str(ore.id),
			"name": str(ore.display_name),
			"icon_path": str(ore.icon_path) if "icon_path" in ore else "",
			"rarity": int(ore.rarity) if "rarity" in ore else 0,
			"stack_size": int(ore.stack_size) if "stack_size" in ore else 1,
		}
		var dep_item: bool = vault.deposit_item(pid, personal, item_dict, 2)
		_ok("vault item deposit succeeded", dep_item)
		var vdata2: Dictionary = vault.open_vault(pid, personal)
		var slots: Array = vdata2.get("slots", [])
		var occupied := -1
		for i in range(slots.size()):
			if not slots[i].is_empty() and str(slots[i].get("id", "")) == str(ore.id):
				occupied = i
				break
		_ok("the deposited item is in a vault slot", occupied >= 0, "(slot %d)" % occupied)
		if occupied >= 0:
			var wres: Dictionary = vault.withdraw_item(pid, personal, occupied, 2)
			_ok("vault item withdrawal returned the item", not wres.is_empty(), "(%s)" % str(wres))
	await _shot("playthrough_6_vault")

## Stage 11: the banker's vault opens from the action menu. Proves the
## walk-up -> Bank path reaches the real panel, not just the service API.
func _stage_bank_menu(player) -> void:
	var banker = load("res://data/npc/npc_banker_village.tres")
	_ok("banker data loaded", banker != null)
	if banker == null:
		return
	var inst = get_tree().current_scene
	var npc = load("res://core/entities/npc_entity.gd").new()
	npc.display_name = "Village Banker"
	npc.npc_data = banker
	npc.global_position = player.global_position + _forward(player) * 2.0
	inst.add_child(npc)
	await get_tree().process_frame
	var es := get_tree().root.get_node_or_null("EntityService")
	var tm := get_tree().root.get_node_or_null("TargetingManager")
	if es and str(npc.get("entity_id")) == "":
		es.register_entity(npc)
	if tm and str(npc.get("entity_id")) != "":
		tm.register_targetable(str(npc.get("entity_id")), "npc", npc,
			npc.display_name, npc.global_position, npc.entity_type)
	await get_tree().process_frame

	_key(KEY_E)
	await _settle(0.6)
	var menu = player.get("_action_menu")
	_ok("E opened the banker action menu", menu != null and menu.visible)
	if menu != null:
		menu._on_action_selected("bank")
		await _settle(0.5)
	var mm := get_tree().root.get_node_or_null("MenuManager")
	if mm == null and get_tree().current_scene != null:
		var hud = get_tree().current_scene.get_node_or_null("HudLayer")
		mm = hud.get_node_or_null("MenuManager") if hud else null
	_ok("MenuManager resolved", mm != null)
	if mm != null:
		var bank_panel: Control = mm.get_panel_node("bank")
		_ok("the bank panel is showing after the Bank action",
			bank_panel != null and bank_panel.visible,
			"(panel=%s)" % str(bank_panel))
		if bank_panel != null and bank_panel.has_method("close"):
			bank_panel.close()
	await _shot("playthrough_7_bank")
