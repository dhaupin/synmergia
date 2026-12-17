## test_premium_lock.gd -- the premium vault's LOCK surface.
##
## Round 24 gave the vendor shelf a Lock chip: a gated ware used to draw
## exactly like a buyable one, so the shelf hid its own gate. The premium
## vault had the same defect -- every SKU drew a bare Purchase button.
##
## This gate asks three questions:
##   1. a SKU above the buyer's level answers {locked, reason} from the
##      SERVICE (the panel never invents a gate);
##   2. checkout refuses a locked SKU by the same reason, so the chip and
##      the till can never disagree;
##   3. the panel draws the Lock chip (the same CaptionLabel variation the
##      vendor shelf uses) with the reason as tooltip and NO Purchase
##      button, while an unlocked row keeps Purchase.
##
## Run:
##   godot --headless --path . --script res://tests/test_premium_lock.gd

extends SceneTree

const InvCompPath = "res://core/components/inventory_component.gd"
const ShopServicePath = "res://core/services/premium_shop_service.gd"
const PremiumPanelPath = "res://ui/components/premium_shop_ui.gd"

const LOCKED_SKU := "sigil_pack_charter"
const OPEN_SKU := "sigil_pack_pouch"
const LOCKED_AT_LEVEL := 10
const YOUNG := "premium_lock_young"
const VETERAN := "premium_lock_veteran"

var _checks: int = 0
var _fails: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS  ", label, (" -- " + detail) if detail != "" else "")
	else:
		_fails += 1
		printerr("FAIL  ", label, (" -- " + detail) if detail != "" else "")


## A real registered body (the same door test_craft_flow uses): the level
## gate reads EntityService, not a duck's local integer.
func _body(pid: String, level: int) -> Node:
	var BodyScript = load("res://entities/player/player_base.gd")
	var body: Node = BodyScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	var es: Node = root.get_node_or_null("EntityService")
	if es != null and es.has_method("register_entity"):
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _bag(pid: String, inv_svc, InvComp) -> Node:
	var bag = InvComp.new()
	bag.set_owner_id(pid)
	root.add_child(bag)
	inv_svc.register_inventory(pid, bag)
	return bag


func _find_sku(rows: Array, sku_id: String) -> Dictionary:
	for row in rows:
		if row is Dictionary and str(row.get("sku_id", "")) == sku_id:
			return row
	return {}


func _run() -> void:
	await process_frame
	await process_frame
	var inv_svc: Node = root.get_node_or_null("InventoryService")
	var ds: Node = root.get_node_or_null("DataService")
	if inv_svc == null or ds == null:
		_check("the purse and the catalog are up", false,
			"inventory=%s data=%s" % [str(inv_svc != null), str(ds != null)])
		_finish()
		return
	var InvComp = load(InvCompPath)
	var ShopServiceScript = load(ShopServicePath)
	var PremiumPanelScript = load(PremiumPanelPath)
	var svc = ShopServiceScript.singleton()
	root.add_child(svc)

	# ---- 1. The catalog authors the lock, and the SERVICE answers it ------
	var rows: Array = svc.get_skus(YOUNG)
	var locked_row := _find_sku(rows, LOCKED_SKU)
	var open_row := _find_sku(rows, OPEN_SKU)
	_check("both SKUs resolve from the authored checkout board",
		not locked_row.is_empty() and not open_row.is_empty(),
		"rows=%d" % rows.size())
	_check("the charter authors its level lock at data",
		int(locked_row.get("min_level", 0)) == LOCKED_AT_LEVEL,
		"min_level=%s" % str(locked_row.get("min_level", "?")))
	_bag(YOUNG, inv_svc, InvComp)
	_body(YOUNG, 1)
	var locked: Dictionary = svc.lock_for(YOUNG, locked_row)
	_check("a level-1 buyer is LOCKED out of the charter, with the reason",
		bool(locked.get("locked", false))
			and str(locked.get("reason", "")).contains("level %d" % LOCKED_AT_LEVEL),
		"locked=%s reason='%s'" % [str(locked.get("locked", "?")), str(locked.get("reason", ""))])
	var open_lock: Dictionary = svc.lock_for(YOUNG, open_row)
	_check("the pouch is open to the same buyer", not bool(open_lock.get("locked", true)),
		"reason='%s'" % str(open_lock.get("reason", "")))

	# ---- 2. The till refuses exactly what the chip says ------------------
	var refused: Dictionary = svc.begin_purchase(YOUNG, LOCKED_SKU)
	_check("checkout refuses the locked charter BY THE SAME REASON",
		not bool(refused.get("success", true))
			and str(refused.get("value", "")) == str(locked.get("reason", "")),
		"value='%s'" % str(refused.get("value", "")))
	_check("the refused checkout opened NO order", svc.get_open_order(YOUNG).is_empty())
	_check("no sigil was minted by the refused checkout",
		int(svc.get_sigil_balance(YOUNG)) == 0)

	# ---- 3. A resolved body above the lock opens the same SKU -------------
	_bag(VETERAN, inv_svc, InvComp)
	_body(VETERAN, LOCKED_AT_LEVEL + 2)
	var veteran_lock: Dictionary = svc.lock_for(VETERAN, locked_row)
	_check("a level-%d buyer clears the charter's lock" % (LOCKED_AT_LEVEL + 2),
		not bool(veteran_lock.get("locked", true)),
		"reason='%s'" % str(veteran_lock.get("reason", "")))
	var opened: Dictionary = svc.begin_purchase(VETERAN, LOCKED_SKU)
	_check("the cleared charter opens checkout", bool(opened.get("success", false)),
		"value='%s'" % str(opened.get("value", "")))

	# ---- 4. The panel draws the chip, not a dead button -------------------
	var panel = PremiumPanelScript.new()
	root.add_child(panel)
	panel.open(YOUNG)
	await process_frame
	# The vault list rides a scroll body now (the board stays 460x520 and the
	# rows scroll inside it), so the rows box is found through the shell.
	var rows_box: Node = panel.find_child("Rows", true, false)
	_check("the vault panel built its SKU rows", rows_box != null and rows_box.get_child_count() > 0,
		"rows=%d" % (rows_box.get_child_count() if rows_box != null else -1))
	if rows_box == null:
		_finish()
		return
	# The board stays inside the frame and the list scrolls: the old column
	# grew the panel to 1179 px on a 1280x720 canvas and cut every row past
	# the fold.
	var vault_scroll: ScrollContainer = panel.find_child("VaultScroll", true, false) as ScrollContainer
	var vault_board: Control = panel.get_panel()
	# The authored canvas is 1280x720; a headless host reports a taller window,
	# so the law is measured against the canvas the game really draws in.
	var canvas_h: float = 720.0
	var board_min_h: float = vault_board.get_combined_minimum_size().y if vault_board != null else -1.0
	_check("the vault board fits the 720 canvas and its rows ride a scroll body",
		vault_board != null and vault_scroll != null and vault_scroll.is_ancestor_of(rows_box)
			and board_min_h <= canvas_h + 0.5,
		"board_min_h=%.1f canvas_h=%.1f scroll=%s" % [board_min_h, canvas_h, str(vault_scroll != null)])
	var chip_row: Node = rows_box.get_node_or_null("Sku_%s" % LOCKED_SKU)
	var buy_row: Node = rows_box.get_node_or_null("Sku_%s" % OPEN_SKU)
	_check("the locked row is named for its SKU", chip_row != null)
	if chip_row != null:
		var chip: Node = chip_row.find_child("Lock", true, false)
		_check("the locked row draws the Lock chip (the vendor shelf's CaptionLabel)",
			chip != null and chip is Label and bool(chip.get("visible"))
				and str(chip.get("theme_type_variation")) == "CaptionLabel",
			"chip=%s" % str(chip != null))
		_check("the chip's tooltip IS the till's reason (one answer, no drift)",
			chip != null and str(chip.get("tooltip_text")) == str(locked.get("reason", "")),
			"tooltip='%s' till='%s'" % [
				(str(chip.get("tooltip_text")) if chip != null else ""),
				str(locked.get("reason", ""))])
		_check("the locked row offers NO Purchase button",
			chip_row.find_child("Purchase", true, false) == null)
	_check("the buyable row still offers Purchase",
		buy_row != null and buy_row.find_child("Purchase", true, false) != null)
	if buy_row != null:
		var open_chip: Node = buy_row.find_child("Lock", true, false)
		_check("the buyable row shows no Lock chip",
			open_chip == null or not bool(open_chip.get("visible")))

	_finish()


func _finish() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.queue_free()
	if _fails == 0:
		print("PREMIUM LOCK RECEIPT PASSED (%d checks)" % _checks)
		quit(0)
	else:
		push_error("PREMIUM LOCK RECEIPT FAILED (%d/%d)" % [_fails, _checks])
		quit(1)
