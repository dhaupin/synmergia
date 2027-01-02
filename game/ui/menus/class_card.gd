## ClassCard - Class selection card for character select
extends PanelContainer
class_name ClassCard
const CharacterClass = preload("res://core/schemas/character_class.gd")
const Species = preload("res://core/schemas/species.gd")


signal class_selected(class_id: String)

var cls: CharacterClass

@onready var art_rect: Control = get_node_or_null("Art") as Control
@onready var name_label: Label = $Margin/VBox/Name
@onready var role_label: Label = $Margin/VBox/Role
@onready var desc_label: Label = $Margin/VBox/Desc
@onready var resource_label: Label = $Margin/VBox/ResourceLabel
@onready var armor_label: Label = $Margin/VBox/ArmorLabel
@onready var skills_label: Label = $Margin/VBox/SkillsLabel
@onready var select_btn: Button = $Margin/VBox/SelectBtn


func _ready() -> void:
	select_btn.pressed.connect(_on_select)


## Concept art behind the card text (card_art.gd paints it full-bleed with a
## palette veil). A class without art keeps the plain card surface.
func _apply_art(class_id: String) -> void:
	if art_rect == null or not art_rect.has_method("set_art"):
		return
	var path := "res://ui/textures/classes/card_%s.webp" % class_id
	if ResourceLoader.exists(path):
		art_rect.set_art(load(path) as Texture2D)


func setup(c: CharacterClass, _sp: Species) -> void:
	cls = c
	name_label.text = c.display_name
	desc_label.text = c.description if c.description else ""
	_apply_art(String(c.id))
	role_label.text = CharacterClass.role_label(c.role)

	resource_label.text = "Resource: " + CharacterClass.resource_label(c.resource_type)

	var armor_pieces := []
	var armor := c.can_use_armor
	if armor.get("cloth", false):
		armor_pieces.append("Cloth")
	if armor.get("leather", false):
		armor_pieces.append("Leather")
	if armor.get("mail", false):
		armor_pieces.append("Mail")
	if armor.get("plate", false):
		armor_pieces.append("Plate")
	armor_label.text = "Armor: " + (" / ".join(armor_pieces) if armor_pieces else "None")

	var all_skills := c.starting_skills.size()
	for v in c.skill_tree_unlocks.values():
		all_skills += v.size()
	skills_label.text = "Skills: %d unlocked" % all_skills

	# Accessibility & Agent-Action layer: name the CHOICE ("Play Warrior", with
	# the consequence spelled out). The description carries role, resource,
	# armor and skill count because those are drawn as plain Labels -- a screen
	# reader never reaches them, so the button must speak them. Read the labels
	# AFTER they are set: reading role_label first announced the scene's
	# placeholder for every class.
	#
	# "Select" is what this button DOES -- it lights the card and enables Enter
	# World. The detail used to promise "Creates the character and enters the
	# world", so a blind player pressed it, heard nothing further and waited for
	# a world that never came.
	var UIStyles = preload("res://ui/components/ui_styles.gd")
	UIStyles.apply_accessibility(
		select_btn,
		"Play %s" % c.display_name,
		"%s. %s. %s. %s. Picks this class for Enter World." % [
			role_label.text, resource_label.text, armor_label.text, skills_label.text,
		]
	)


func _on_select() -> void:
	if cls:
		class_selected.emit(cls.id)
