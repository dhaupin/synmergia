## StarterKitData - the new-character grant tables.
## The service owns the fresh-confirm gate and the grant/ledger behavior;
## this record owns which items and how much gold each role (and class)
## receives.
##
## Two surfaces, and the reason for the second one:
##   items_by_role  - one row per ROLE (1..6). A role row is the fallback, and
##                    its weapon has to be legal for EVERY class in that role,
##                    i.e. it sits in the intersection of three classes'
##                    can_use_* flags. That is why it can only ever hand a
##                    generic weapon.
##   items_by_class - one row per CLASS id. A weapon that authors
##                    required_class="human_marksman" cannot ride a role row:
##                    the other two classes in the role would receive an item
##                    they cannot equip. So a class row SUPERSEDES its role
##                    row's contents for that one class and nothing else; the
##                    role row still stands for the other two.
extends Resource
class_name StarterKitData

@export var id: String = "starter_kits"
@export var items_by_role: Dictionary = {}
## Keyed by the class id (`CharacterClassSchema.id`), NOT by role. Values are
## item-id arrays. A class row replaces the role row's items for that class.
@export var items_by_class: Dictionary = {}
## Universal grant appended to every role (the soulbound starter tablet).
## Kept separate from items_by_role so one record can never leave a role
## without the interaction-layer tool.
@export var guaranteed_items: Array = []
@export var gold_by_role: Dictionary = {}


## Item ids for a role. A missing role is an empty kit, not a fallback to
## another role's contents.
func items_for(role: int) -> Array:
	var value = items_by_role.get(role, [])
	return value if value is Array else []


## Item ids for one class: the class row when authored, else the role row.
## The class id is a STRING because that is what the class record's own `id`
## is; an empty id asks for the role row explicitly.
func items_for_class(role: int, class_id: String) -> Array:
	if not class_id.is_empty() and items_by_class.has(class_id):
		return class_items_for(class_id)
	return items_for(role)


## A class row's items. A missing class is an empty kit -- never another
## class's contents.
func class_items_for(class_id: String) -> Array:
	var value = items_by_class.get(class_id, [])
	return value if value is Array else []


## Universal item ids every role receives.
func guaranteed_for_all() -> Array:
	return guaranteed_items.duplicate()


## Starting gold for a role. A missing role grants none.
func gold_for(role: int) -> int:
	return int(gold_by_role.get(role, 0))


## The named reason this record cannot be installed, or "" when it can.
## Structural only: the record cannot ask whether a class id EXISTS (that is
## the class catalog's law), so a caller that wants a full check resolves the
## id against `DataService.get_class_definition`/the class records. Everything
## this record owns -- one row per role, a gold row per role, and class rows
## that are non-empty lists of non-empty ids -- is refused here by name.
func refusal() -> String:
	if id.is_empty():
		return "id is empty"
	if items_by_role.is_empty():
		return "no role rows"
	if gold_by_role.is_empty():
		return "no role gold"
	for role in items_by_role.keys():
		if not (items_by_role[role] is Array):
			return "role %s kit is not a list" % str(role)
		if not gold_by_role.has(role):
			return "role %s has no gold row" % str(role)
	for key in items_by_class.keys():
		if not (key is String) or str(key).is_empty():
			return "class kit key '%s' is not a class id" % str(key)
		var row = items_by_class[key]
		if not (row is Array):
			return "class kit '%s' is not a list" % str(key)
		if (row as Array).is_empty():
			return "class kit '%s' is empty" % str(key)
		for item_id in row:
			if str(item_id).is_empty():
				return "class kit '%s' names an empty item id" % str(key)
	return ""


func is_valid() -> bool:
	return refusal().is_empty()
