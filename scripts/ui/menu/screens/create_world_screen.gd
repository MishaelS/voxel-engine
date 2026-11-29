class_name CreateWorldScreen
extends MenuScreen
## "Create New World": the world name and the seed, each with a button
## that makes up a random one; the game mode and the cheats side by side;
## "World Settings" (NewWorldSettingsScreen: the world's type, the bonus
## chest, the biome to start in, the game rules and which creatures spawn);
## then "Create New World" and "Cancel", each a row of its own. An empty
## seed is random, text is hashed.

## [name, game mode (Player.GameMode), hardcore], in the game's order.
const MODES := [["Survival", 0, false], ["Hardcore", 0, true], ["Creative", 1, false]]
## World types: [name, generator (VoxelWorld.Generator), terrain (WorldSave)].
## Default is Beta 1.7.3's world, 128 high with the sea at 64; Tall
## Mountains the same land 256 high.
const TYPES := [
	["Default", VoxelWorld.Generator.BETA, WorldSave.CLASSIC],
	["Tall Mountains", VoxelWorld.Generator.BETA, WorldSave.TALL],
	["Floating Islands", VoxelWorld.Generator.FLOATING_ISLANDS, WorldSave.FLOATING],
	["Island", VoxelWorld.Generator.SMALL_ISLANDS, WorldSave.CLASSIC],
	["Debug Mode", VoxelWorld.Generator.DEBUG, WorldSave.CLASSIC],
	["Random Blocks", VoxelWorld.Generator.RANDOM_BLOCKS, WorldSave.CLASSIC],
]
const P := UiTheme.PIXEL
const GRAY := Color("a0a0a0")
## A button of a row; two of them and the gap are as wide as the fields.
const HALF := UiTheme.HALF_BUTTON
const FIELD_WIDTH := HALF * 2 + COLUMN_GAP
## Random world names: "The <one of these> <one of those>".
const NAME_FIRST: Array[String] = ["Puny", "Lonely", "Quiet", "Hidden", "Frozen", "Sunken", "Mossy", "Windy", "Golden",
	"Crooked", "Sleepy", "Rusty", "Misty", "Wild", "Old", "Tiny", "Grand", "Lost", "Silent", "Stormy"]
const NAME_SECOND: Array[String] = ["Cottage", "Valley", "Island", "Hollow", "Harbor", "Mine", "Forest", "Meadow", "Castle",
	"Cavern", "Outpost", "Orchard", "Marsh", "Glacier", "Lighthouse", "Quarry", "Village", "Tower", "Garden", "Shore"]

var on_play := Callable()

var _name: LineEdit
var _seed: LineEdit
var _mode := 0 # Survival, like the game
var _mode_button: Button
var _cheats_button: Button
## What World Settings edits (NewWorldSettingsScreen.new_draft).
var _draft := NewWorldSettingsScreen.new_draft()
## Allow Cheats: follows the game mode (on in creative) until set by hand.
var _cheats := false
var _cheats_set := false


func _init(play: Callable) -> void:
	title = "Create New World"
	columns = 1
	on_play = play


func build() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	add_list_item(column)
	column.add_child(_label("World Name"))
	_gap(column, 2)
	_name = _field("New World")
	column.add_child(_with_shuffle(_name, "Random name", func() -> void:
		_name.text = "The %s %s" % [NAME_FIRST.pick_random(), NAME_SECOND.pick_random()]))
	_gap(column, 8)
	column.add_child(_label("Seed"))
	_gap(column, 2)
	_seed = _field("")
	_seed.placeholder_text = Lang.t("Blank for a random seed")
	column.add_child(_with_shuffle(_seed, "Random seed", func() -> void:
		_seed.text = str(randi() << 31 | randi())))
	_gap(column, 8)
	var row := _row(column)
	_mode_button = _button(row, func() -> void:
		_mode = (_mode + 1) % MODES.size()
		if not _cheats_set:
			_cheats = MODES[_mode][1] == 1
		_update_labels())
	_cheats_button = _button(row, func() -> void:
		_cheats = not _cheats
		_cheats_set = true
		_update_labels())
	_gap(column, 4)
	var settings := _make_button("World Settings", func() -> void: menu.push(NewWorldSettingsScreen.new(_draft)))
	settings.custom_minimum_size = Vector2(FIELD_WIDTH, UiTheme.BUTTON_HEIGHT)
	column.add_child(settings)

	for entry: Array in [["Create New World", func() -> void: _create()], ["Cancel", func() -> void: menu.back()]]:
		add_bottom_button(entry[0], entry[1]).custom_minimum_size.x = FIELD_WIDTH

	_update_labels()
	_name.grab_focus.call_deferred()
	_name.select_all.call_deferred()


## A field with the shuffle button beside it, together as wide as the rows.
func _with_shuffle(field: LineEdit, tooltip: String, on_pressed: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", COLUMN_GAP)
	field.custom_minimum_size.x = FIELD_WIDTH - UiTheme.BUTTON_HEIGHT - COLUMN_GAP
	row.add_child(field)
	row.add_child(UiIcons.button(UiIcons.SHUFFLE, tooltip, on_pressed))
	return row


func _label(text: String) -> Label:
	var label := Label.new()
	label.text = Lang.t(text)
	label.add_theme_color_override("font_color", GRAY)
	return label


func _gap(column: VBoxContainer, pixels: int) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, pixels * P)
	column.add_child(spacer)


func _field(text: String) -> LineEdit:
	var field := LineEdit.new()
	field.text = text
	field.custom_minimum_size = Vector2(FIELD_WIDTH, UiTheme.BUTTON_HEIGHT)
	field.max_length = 32
	field.text_submitted.connect(func(_text: String) -> void: _create())
	return field


func _row(column: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", COLUMN_GAP)
	column.add_child(row)
	return row


func _button(row: HBoxContainer, on_pressed: Callable) -> Button:
	var button := _make_button("", on_pressed)
	button.custom_minimum_size = Vector2(HALF, UiTheme.BUTTON_HEIGHT)
	row.add_child(button)
	return button


func _update_labels() -> void:
	_mode_button.text = Lang.t("Mode: %s") % Lang.t(MODES[_mode][0])
	_cheats_button.text = Lang.t("Cheats: %s") % Lang.t("ON" if _cheats and not MODES[_mode][2] else "OFF")
	_cheats_button.disabled = MODES[_mode][2] # (no cheats in Hardcore)


func _create() -> void:
	var hardcore: bool = MODES[_mode][2]
	var type: Array = TYPES[int(_draft.type)]
	var save := WorldSave.create(_name.text, WorldSave.seed_from_text(_seed.text), type[1], MODES[_mode][1],
		_cheats and not hardcore, type[2])
	save.hardcore = hardcore
	# (the debug world is a showcase: no chest in it)
	save.bonus_chest = bool(_draft.bonus_chest) and type[1] != VoxelWorld.Generator.DEBUG
	save.start_biome = str(_draft.start_biome) if type[1] == VoxelWorld.Generator.BETA else ""
	save.start_rules = (_draft.rules as Dictionary).duplicate()
	save.no_spawn = PackedStringArray(_draft.no_spawn as Array)
	save.write_level()
	on_play.call(save)
