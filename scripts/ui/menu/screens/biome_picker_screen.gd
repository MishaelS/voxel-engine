class_name BiomePickerScreen
extends MenuScreen
## The list of biomes to start a new world in (World Settings > Starting
## Biome): a search field over a list of buttons, the picked one dark.

var _biomes := PackedStringArray()
var _picked := ""
var _on_pick := Callable()
var _search: LineEdit
var _buttons: Array[Button] = []


func _init(biomes: PackedStringArray, picked: String, on_pick: Callable) -> void:
	title = "Starting Biome"
	columns = 1
	_biomes = biomes
	_picked = picked
	_on_pick = on_pick


func build() -> void:
	_search = LineEdit.new()
	_search.placeholder_text = Lang.t("Search...")
	_search.custom_minimum_size = Vector2(UiTheme.WIDE_BUTTON, UiTheme.BUTTON_HEIGHT)
	_search.text_changed.connect(func(_text: String) -> void: _filter())
	add_list_item(_search)
	for biome in _biomes:
		var button := add_list_wide_button(NewWorldSettingsScreen.biome_label(biome), func() -> void:
			_on_pick.call(biome)
			menu.back())
		button.disabled = biome == _picked
		button.set_meta("biome", biome)
		_buttons.append(button)
	add_bottom_button("Cancel", func() -> void: menu.back())
	_search.grab_focus.call_deferred()


func _filter() -> void:
	var query := _search.text.strip_edges().to_lower()
	for button in _buttons:
		button.visible = query == "" or button.text.to_lower().contains(query) or str(button.get_meta("biome")).contains(query)
