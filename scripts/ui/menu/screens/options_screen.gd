class_name OptionsScreen
extends MenuScreen
## "Options": the classic look (dirt header and footer, the darker list band,
## stone buttons) with a modern layout. On the left the categories, each with
## a small picture of a block or item; on the right the chosen category's
## settings, one per row: the name, a thin line, a reset arrow (when changed)
## and the control: a switch for toggles, a button for choices, a slider for
## numbers. Groups in a category ("Quality", "Mouse"...) fold away on click.
##
## Categories: General, Player, Audio, Video (with the Quality, Details,
## Performance and Animations groups and the shader pack), Controls (mouse
## and every key binding), Texture Packs, Language, World (in a world) and
## Search (any setting by name). The settings come from Settings categories,
## so a new setting there appears here by itself.

const P := UiTheme.PIXEL
const SIDEBAR_WIDTH := 112 * P
## The sidebar in a narrow window (long names end with "...").
const NARROW_SIDEBAR_WIDTH := 84 * P
const SIDEBAR_GAP := 8 * P
const MAX_LIST_WIDTH := 300 * P
const SIDE_MARGIN := 8 * P
const ROW_HEIGHT := UiTheme.BUTTON_HEIGHT
const HEADER_HEIGHT := 14 * P
const ICON_SIZE := 16 * P
const RESET_SIZE := 12 * P
const LINE_COLOR := Color(0.5, 0.5, 0.5, 0.55)
const DIM_TEXT := Color("a0a0a0")

## [id, English name, icon: block/item name, or "@head" for the player's face]
const CATEGORIES := [
	["general", "General", "grass_plains"],
	["player", "Player", "@head"],
	["audio", "Audio", "jukebox"],
	["video", "Video", "iron_pickaxe"],
	["controls", "Controls", "piston"],
	["texture_packs", "Texture Packs", "painting"],
	["language", "Language", "book"],
	["world", "World", "map"],
	["search", "Search", "sign"],
]
## Settings categories shown as groups of the Video category.
const VIDEO_GROUPS := [
	["video", "General"], ["quality", "Quality"], ["details", "Details"],
	["performance", "Performance"], ["animations", "Animations"],
]
## Settings of the "general" store category shown under Audio instead.
const AUDIO_KEYS := ["master_volume", "music_volume", "records_volume", "weather_volume", "blocks_volume",
	"hostile_volume", "friendly_volume", "players_volume", "ambient_volume", "cave_echo"]

## The category shown last (opening the screen again shows it).
static var _last_category := "general"
## Folded groups by name (kept while the game runs).
static var _folded := {}
## The search text (kept while the game runs).
static var _query := ""

var _category := ""
## Whether the category shown is the one opened next time (the Options'
## own; not a screen's built on this one).
var _remember_category := true
var _body: HBoxContainer
var _sidebar: VBoxContainer
var _side_scroll: ScrollContainer
var _sidebar_buttons := {} # id -> Button
var _rows: VBoxContainer
var _updaters: Array[Callable] = []
var _waiting_action := ""
var _search_results: VBoxContainer
var _reset_icon: Texture2D
var _skin_error := ""


func _init(category: String = "") -> void:
	title = "Options"
	_category = category if category != "" else _last_category


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reset_icon = _make_reset_icon()
	var layout := VBoxContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.offset_top = 16 * P
	layout.offset_bottom = -8 * P
	layout.add_theme_constant_override("separation", 10 * P)
	add_child(layout)

	var title_label := Label.new()
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_color_override("font_color", UiTheme.TITLE_COLOR)
	layout.add_child(title_label)

	var band := Control.new() # holds the body, centered by _layout()
	band.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(band)
	if menu.in_game:
		# No dirt behind the menu in a world: a dark band keeps text readable.
		var shade := ColorRect.new()
		shade.color = Color(0, 0, 0, 0.35)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shade.offset_top = -4 * P
		shade.offset_bottom = 4 * P
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band.add_child(shade)
	_body = HBoxContainer.new()
	_body.add_theme_constant_override("separation", SIDEBAR_GAP)
	band.add_child(_body)
	band.resized.connect(func() -> void: _layout(band))

	_side_scroll = ScrollContainer.new()
	_side_scroll.custom_minimum_size.x = SIDEBAR_WIDTH
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(_side_scroll)
	_sidebar = VBoxContainer.new()
	_sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar.add_theme_constant_override("separation", P)
	_side_scroll.add_child(_sidebar)

	var scroll := ScrollContainer.new()
	list_area = scroll # Menu draws the darker dirt band behind it
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_body.add_child(scroll)
	var padding := MarginContainer.new() # (room for the scroll bar)
	padding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padding.add_theme_constant_override("margin_right", 4 * P)
	scroll.add_child(padding)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 2 * P)
	padding.add_child(_rows)

	_bottom = VBoxContainer.new()
	_bottom.add_theme_constant_override("separation", ROW_GAP)
	var bottom_center := CenterContainer.new()
	bottom_center.add_child(_bottom)
	layout.add_child(bottom_center)
	add_done_button()

	var first := ""
	for entry: Array in _categories():
		if first == "":
			first = entry[0]
		_sidebar.add_child(_category_button(entry[0], entry[1], entry[2]))
	if not _sidebar_buttons.has(_category):
		_category = first
	show_category(_category)


## The categories of the sidebar: [id, English name, icon] each. Screens
## built on this one (NewWorldSettingsScreen) give their own, with their
## own _entries().
func _categories() -> Array:
	var result := []
	for entry: Array in CATEGORIES:
		if entry[0] == "world" and menu.world == null:
			continue
		result.append(entry)
	return result


## Centers the sidebar and list, at most MAX_LIST_WIDTH wide; a narrow
## window gets a narrower sidebar.
func _layout(band: Control) -> void:
	_side_scroll.custom_minimum_size.x = SIDEBAR_WIDTH if band.size.x >= 400 * P else NARROW_SIDEBAR_WIDTH
	var width := minf(band.size.x - 2.0 * SIDE_MARGIN, SIDEBAR_WIDTH + SIDEBAR_GAP + MAX_LIST_WIDTH)
	_body.position = Vector2(floorf((band.size.x - width) / 2.0), 0)
	_body.size = Vector2(width, band.size.y)


## Shows a category's settings on the right.
func show_category(id: String) -> void:
	_category = id
	if _remember_category:
		_last_category = id
	_waiting_action = ""
	for key: String in _sidebar_buttons:
		_style_category_button(_sidebar_buttons[key], key == id)
	_updaters.clear()
	_search_results = null
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if id == "search":
		_build_search()
	else:
		_add_entries(_rows, _entries(id), true)
	refresh()
	(list_area as ScrollContainer).scroll_vertical = 0


func refresh() -> void:
	super.refresh()
	for updater in _updaters:
		updater.call()


func capture_key(event: InputEventKey) -> bool:
	if _waiting_action == "":
		return false
	if event.keycode != KEY_ESCAPE:
		KeyBindings.rebind(_waiting_action, event.physical_keycode)
		Settings.save_settings()
	_waiting_action = ""
	refresh()
	return true


# --- What each category holds --------------------------------------------------

## A category's rows: {"group": name} starts a group; {"label": name,
## "build": f() -> Control} is a row found by Search; {"build": ...} alone is
## a row Search skips (pictures, pack lists).
func _entries(id: String) -> Array:
	var result := []
	match id:
		"general":
			for setting: Setting in Settings.in_category("general"):
				if not setting.key in AUDIO_KEYS:
					result.append(_setting_entry(setting))
			result.append({"group": "Other"})
			for setting: Setting in Settings.in_category("other"):
				result.append(_setting_entry(setting))
			result.append({"label": "Open Game Folder", "build": func() -> Control:
				return _wide_button("Open Game Folder", GameFolder.open)})
		"audio":
			result.append({"group": "Volume"})
			for key: String in AUDIO_KEYS:
				result.append(_setting_entry(Settings.get_setting(key)))
		"video":
			for group: Array in VIDEO_GROUPS:
				result.append({"group": group[1]})
				for setting: Setting in Settings.in_category(group[0]):
					result.append(_setting_entry(setting))
			result.append({"group": "Shaders"})
			result.append({"label": "Shader Pack", "build": _shader_pack_row})
		"controls":
			if Settings.phone_mode_available: # (debug builds only for now)
				result.append(_setting_entry(Settings.get_setting("control_mode")))
				result.append({"group": "Touch Screen"})
				result.append(_setting_entry(Settings.get_setting("touch_button_size")))
			result.append({"group": "Mouse"})
			for setting: Setting in Settings.in_category("controls"):
				if not setting.key in ["control_mode", "touch_button_size", "controller_look_speed", "controller_hints"]:
					result.append(_setting_entry(setting))
			# A controller (Gamepad): its picture, its look speed and what its
			# buttons do (not rebound; its button pictures by its kind).
			result.append({"group": "Controller"})
			result.append({"build": func() -> Control: return ControllerLayout.new()})
			result.append({"build": _controller_note})
			result.append(_setting_entry(Settings.get_setting("controller_look_speed")))
			result.append(_setting_entry(Settings.get_setting("controller_hints")))
			for list: Array in [GamepadGlyphs.IN_WORLD, GamepadGlyphs.IN_MENUS]:
				if list == GamepadGlyphs.IN_MENUS:
					result.append({"build": func() -> Control: return _dim_line("In the menus and windows:")})
				for entry: Array in list:
					result.append({"label": entry[1], "build": _glyph_row.bind(entry[0], entry[1])})
			var category := ""
			for binding: Array in KeyBindings.ACTIONS:
				if binding[2] != category:
					category = binding[2]
					result.append({"group": category})
				result.append({"label": binding[1], "build": _key_row.bind(binding[0], binding[1])})
			result.append({"build": func() -> Control:
				return _wide_button("Reset Keys", func() -> void:
					KeyBindings.reset_all()
					Settings.save_settings()
					_waiting_action = ""
					refresh())})
		"player":
			result.append({"build": func() -> Control:
				var preview := PlayerSettingsScreen.SkinPreview.new()
				preview.custom_minimum_size = Vector2(0, 84 * P)
				return preview})
			result.append({"label": "Name", "build": _name_row})
			result.append({"label": "Name Color", "build": _name_color_row})
			result.append({"label": "Skin", "build": _skin_row})
			result.append({"build": func() -> Control:
				var status := Label.new()
				status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				status.add_theme_color_override("font_color", Color("ff7070"))
				_updaters.append(func() -> void:
					status.text = _skin_error
					status.visible = _skin_error != "")
				return status})
		"texture_packs":
			result.append({"build": _texture_pack_list})
		"language":
			result.append({"build": _language_list})
		"world":
			var world := menu.world
			if world:
				result.append({"group": "Game Rules"})
				for rule_name in GameRules.names():
					result.append(_setting_entry(WorldSettingsScreen._rule_setting(world, rule_name)))
				result.append({"group": "World Generation"})
				if world.save == null:
					result.append(_setting_entry(Setting.choice("generator", "Generator",
						PackedStringArray(WorldSettingsScreen.GENERATORS), 0).bind(
							func() -> Variant: return int(world.generator),
							func(value: Variant) -> void: world.generator = value)))
				result.append({"label": "Seed", "build": func() -> Control:
					var value := Label.new()
					value.text = str(world.world_seed)
					value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
					value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
					return _row("Seed", value)})
				if world.save == null:
					result.append({"build": func() -> Control:
						return _wide_button("Regenerate World (same seed)", func() -> void:
							world.generate()
							menu.close())})
					result.append({"build": func() -> Control:
						return _wide_button("New World (random seed)", func() -> void:
							world.world_seed = randi()
							world.generate()
							menu.close())})
	return result


func _setting_entry(setting: Setting) -> Dictionary:
	return {"label": setting.label, "build": _setting_row.bind(setting)}


## Adds rows to `parent`; with `groups`, each group's rows go under a header
## that folds them away.
func _add_entries(parent: VBoxContainer, entries: Array, groups: bool) -> void:
	var target := parent
	for entry: Dictionary in entries:
		if entry.has("group"):
			if not groups:
				continue
			var group_name: String = entry["group"]
			var content := VBoxContainer.new()
			content.add_theme_constant_override("separation", 2 * P)
			content.visible = not _folded.get(group_name, false)
			parent.add_child(_group_header(group_name, content))
			parent.add_child(content)
			target = content
		else:
			target.add_child((entry["build"] as Callable).call())


func _build_search() -> void:
	var field := LineEdit.new()
	field.text = _query
	field.placeholder_text = Lang.t("Search...")
	field.custom_minimum_size.y = ROW_HEIGHT
	field.clear_button_enabled = true
	field.text_changed.connect(func(text: String) -> void:
		_query = text
		_fill_search())
	_rows.add_child(field)
	_search_results = VBoxContainer.new()
	_search_results.add_theme_constant_override("separation", 2 * P)
	_rows.add_child(_search_results)
	_fill_search()
	field.call_deferred("grab_focus")


## The rows of every category whose name has the search text, under the
## category's name.
func _fill_search() -> void:
	_updaters.clear()
	for child in _search_results.get_children():
		_search_results.remove_child(child)
		child.queue_free()
	var query := _query.strip_edges().to_lower()
	if query == "":
		return
	var found := false
	for category: Array in CATEGORIES:
		if category[0] == "search" or not _sidebar_buttons.has(category[0]):
			continue
		var matches := []
		for entry: Dictionary in _entries(category[0]):
			if entry.has("label") and Lang.t(entry["label"]).to_lower().contains(query):
				matches.append(entry)
		if matches.is_empty():
			continue
		found = true
		var header := Label.new()
		header.text = category[1]
		header.custom_minimum_size.y = HEADER_HEIGHT
		header.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		header.add_theme_color_override("font_color", DIM_TEXT)
		_search_results.add_child(header)
		_add_entries(_search_results, matches, false)
	if not found:
		var none := Label.new()
		none.text = "Nothing found"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.add_theme_color_override("font_color", DIM_TEXT)
		_search_results.add_child(none)
	refresh()


# --- Rows ----------------------------------------------------------------------

## A row: the name, a thin line, the reset arrow and the control.
## `is_default` / `reset` drive the arrow (no arrow without them).
func _row(label_text: String, control: Control, is_default := Callable(), reset := Callable()) -> SettingRow:
	var row := SettingRow.new()
	row.custom_minimum_size.y = ROW_HEIGHT
	var label := Label.new()
	label.text = label_text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.label = label
	row.add_child(label)
	if reset.is_valid():
		var button := Button.new()
		button.icon = _reset_icon
		button.flat = true
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "Reset"
		button.add_theme_color_override("icon_normal_color", DIM_TEXT)
		button.add_theme_color_override("icon_hover_color", UiTheme.HOVER_TEXT_COLOR)
		button.add_theme_color_override("icon_pressed_color", UiTheme.HOVER_TEXT_COLOR)
		button.pressed.connect(func() -> void:
			reset.call()
			refresh())
		row.reset = button
		row.add_child(button)
		_updaters.append(func() -> void: button.visible = not is_default.call())
	row.control = control
	row.add_child(control)
	return row


func _setting_row(setting: Setting) -> Control:
	var control: Control
	match setting.kind:
		Setting.Kind.BOOL:
			# One stone button saying ON / OFF (clearer than a sliding switch).
			var toggle := Button.new()
			toggle.focus_mode = Control.FOCUS_NONE
			toggle.clip_text = true
			toggle.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			toggle.pressed.connect(func() -> void:
				setting.set_value(not setting.get_value())
				refresh())
			_updaters.append(func() -> void: toggle.text = Lang.t("ON" if bool(setting.get_value()) else "OFF"))
			control = toggle
		Setting.Kind.CHOICE:
			var button := Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.clip_text = true
			button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED # (display_value translates)
			button.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
			button.gui_input.connect(func(event: InputEvent) -> void:
				# Right click: the previous choice.
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
					button.set_meta("back", true))
			button.pressed.connect(func() -> void:
				var step := -1 if button.get_meta("back", false) else 1
				button.set_meta("back", false)
				setting.set_value(posmod(int(setting.get_value()) + step, setting.choices.size()))
				refresh())
			_updaters.append(func() -> void: button.text = setting.display_value())
			control = button
		_:
			var slider := _make_slider(setting)
			var label := slider.get_node("Text") as Label
			slider.value_changed.connect(func(_value: float) -> void:
				label.text = setting.display_value()
				refresh())
			_updaters.append(func() -> void:
				(slider as HSlider).set_value_no_signal(setting.get_value())
				label.text = setting.display_value())
			control = slider
	if setting.tooltip:
		control.tooltip_text = setting.tooltip
	return _row(setting.label, control,
		func() -> bool: return setting.get_value() == setting.sanitize(setting.default_value),
		func() -> void: setting.set_value(setting.default_value))


func _key_row(action: String, label_text: String) -> Control:
	var key := _make_button("", func() -> void:
		_waiting_action = action
		refresh())
	_updaters.append(func() -> void:
		if action == _waiting_action:
			key.text = "> %s <" % KeyBindings.key_name(action)
			key.add_theme_color_override("font_color", UiTheme.HOVER_TEXT_COLOR)
		else:
			key.text = KeyBindings.key_name(action)
			if KeyBindings.has_conflict(action):
				key.add_theme_color_override("font_color", UiTheme.WARNING_COLOR)
			else:
				key.remove_theme_color_override("font_color"))
	return _row(label_text, key,
		func() -> bool: return KeyBindings.is_default(action),
		func() -> void:
			KeyBindings.reset(action)
			Settings.save_settings())


## Which controller is connected (its pictures are used), or none.
func _controller_note() -> Control:
	var text := Lang.t("No controller connected: plug one in and press a button")
	if Gamepad.connected():
		text = Lang.t("Controller: %s") % GamepadGlyphs.kind_name()
	var label := _dim_line(text)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return label


func _dim_line(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", DIM_TEXT)
	return label


## A control of the controller: what it does, its button pictures.
func _glyph_row(keys: Array, label_text: String) -> Control:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2 * P)
	for key: Variant in keys:
		var icon := TextureRect.new()
		icon.texture = GamepadGlyphs.icon(key)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(15, 15) * P
		box.add_child(icon)
	return _row(label_text, box)


func _shader_pack_row() -> Control:
	var button := _make_button("", func() -> void: menu.push(ShadersScreen.new()))
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_updaters.append(func() -> void:
		var pack := ShaderPacks.current
		button.text = Lang.t(pack.name) if pack.builtin else pack.name)
	return _row("Shader Pack", button)


func _name_row() -> Control:
	var field := LineEdit.new()
	field.text = Net.player_name
	field.max_length = 16
	field.placeholder_text = Lang.t("Your Name")
	field.text_changed.connect(func(text: String) -> void:
		var clean := text.strip_edges()
		if clean != "":
			Net.player_name = clean
			Net.save_config())
	return _row("Name", field)


func _name_color_row() -> Control:
	var button := _make_button("", func() -> void:
		PlayerProfile.name_color = (PlayerProfile.name_color + 1) % PlayerProfile.COLORS.size()
		PlayerProfile.save_profile()
		Net.send_look()
		refresh())
	_updaters.append(func() -> void:
		button.text = Lang.t(PlayerProfile.COLORS[PlayerProfile.name_color][0])
		button.add_theme_color_override("font_color", PlayerProfile.color_of(PlayerProfile.name_color)))
	return _row("Name Color", button,
		func() -> bool: return PlayerProfile.name_color == 0,
		func() -> void:
			PlayerProfile.name_color = 0
			PlayerProfile.save_profile()
			Net.send_look())


func _skin_row() -> Control:
	var button := _make_button("Choose Skin...", _choose_skin)
	return _row("Skin", button,
		func() -> bool: return not FileAccess.file_exists(PlayerProfile.SKIN_PATH),
		func() -> void:
			PlayerProfile.reset_skin()
			_skin_error = "")


func _choose_skin() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png ; PNG"])
	dialog.use_native_dialog = true
	dialog.title = Lang.t("Choose Skin...")
	dialog.file_selected.connect(func(path: String) -> void:
		var error := PlayerProfile.load_skin_file(path)
		_skin_error = Lang.t(error) if error != "" else ""
		refresh()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.6)


## The texture packs, in two groups that fold like the others:
## - Selected Texture Packs: the ones on, numbered (the first one's files
##   win, then the next one's), with arrows to move them and a "-" to take
##   one off; the game's own textures ("Default") always under them;
## - Available Texture Packs: the others, a "+" (or a click on the row)
##   puts one on, on top.
## A pack's picture, name and pack.txt (its two lines; Beta's colour codes,
## "§" and a letter, are shown in their colours). The choice is kept at
## once, but the textures are taken when the game starts: Apply Texture
## Packs (when the choice differs from the packs in use) restarts the game
## (in a world: saved first, after asking).
func _texture_pack_list() -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2 * P)
	var on := Settings.texture_packs.duplicate()
	var there := TexturePacks.names()
	for pack in on.duplicate():
		if not there.has(pack):
			on.remove_at(on.find(pack)) # (taken out of the folder)
	var change := func(list: PackedStringArray) -> void:
		Settings.set_texture_packs(list)
		show_category("texture_packs")
	var apply := _wide_button("Apply Texture Packs", _apply_texture_packs)
	apply.disabled = on == TexturePacks.active()
	apply.tooltip_text = Lang.t("Restarts the game with the packs chosen")
	column.add_child(apply)

	var selected := VBoxContainer.new()
	selected.add_theme_constant_override("separation", 2 * P)
	selected.visible = not _folded.get("Selected Texture Packs", false)
	column.add_child(_group_header("Selected Texture Packs", selected))
	column.add_child(selected)
	for i in on.size():
		var pack := on[i]
		var take_off := func() -> void:
			var list := on.duplicate()
			list.remove_at(i)
			change.call(list)
		var buttons: Array[Button] = []
		for step in [-1, 1]:
			var to: int = i + step
			var arrow := _make_button("▲" if step < 0 else "▼", func() -> void:
				var list := on.duplicate()
				list[i] = list[to]
				list[to] = pack
				change.call(list))
			arrow.disabled = to < 0 or to >= on.size()
			arrow.tooltip_text = Lang.t("Higher: its files win") if step < 0 else Lang.t("Lower")
			buttons.append(arrow)
		var minus := _make_button("-", take_off)
		minus.tooltip_text = Lang.t("Take it off")
		buttons.append(minus)
		selected.add_child(_pack_row(pack, "%d. " % (i + 1), take_off, buttons))
	selected.add_child(_pack_row("", "", Callable(), []))

	var available := VBoxContainer.new()
	available.add_theme_constant_override("separation", 2 * P)
	available.visible = not _folded.get("Available Texture Packs", false)
	column.add_child(_group_header("Available Texture Packs", available))
	column.add_child(available)
	for pack in there:
		if on.has(pack):
			continue
		var put_on := func() -> void:
			var list := PackedStringArray([pack])
			list.append_array(on)
			change.call(list)
		var plus := _make_button("+", put_on)
		plus.tooltip_text = Lang.t("Put it on")
		available.add_child(_pack_row(pack, "", put_on, [plus]))
	if available.get_child_count() == 0:
		var none := Label.new()
		none.text = "No other packs in the pack folder"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.add_theme_color_override("font_color", DIM_TEXT)
		available.add_child(none)

	var note := Label.new()
	note.text = "Several packs can be on: the higher one's files win, the game's fill in the rest. Beta 1.7.3 texture packs (.zip or a folder) go into the pack folder."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_color_override("font_color", DIM_TEXT)
	column.add_child(note)
	column.add_child(_wide_button("Open Pack Folder", func() -> void:
		DirAccess.make_dir_recursive_absolute(TexturePacks.folder)
		OS.shell_open(ProjectSettings.globalize_path(TexturePacks.folder))))
	return column


## Restarts the game so the packs chosen are taken (in a world: asks, then
## saves it first).
func _apply_texture_packs() -> void:
	var restart := func() -> void:
		var game := get_tree().get_first_node_in_group("game")
		if game and game.has_method("save_game"):
			game.save_game()
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
		get_tree().quit()
	if get_tree().get_first_node_in_group("game"):
		menu.push(ConfirmScreen.new("Apply texture packs?", Lang.t("The game restarts; the world is saved first."),
			"Restart", restart))
	else:
		restart.call()


const PACK_ICON := 32 * P
## Beta's colour codes ("§" and 0-9 or a-f) in a pack's description.
const PACK_COLORS := {"0": "000000", "1": "0000aa", "2": "00aa00", "3": "00aaaa", "4": "aa0000",
	"5": "aa00aa", "6": "ffaa00", "7": "aaaaaa", "8": "555555", "9": "5555ff", "a": "55ff55",
	"b": "55ffff", "c": "ff5555", "d": "ff55ff", "e": "ffff55", "f": "ffffff"}


## A pack's row: its picture, its name (`prefix` before it) and description,
## the buttons at its right; dark, framed when the mouse is on it. A click on
## the row does `on_pressed` (none for Default).
func _pack_row(pack: String, prefix: String, on_pressed: Callable, buttons: Array[Button]) -> Control:
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, PACK_ICON + 4 * P)
	row.focus_mode = Control.FOCUS_NONE
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0.35)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(0, 0, 0, 0.85)
	hover.border_color = Color("a0a0a0")
	hover.set_border_width_all(P)
	for state in ["normal", "disabled", "focus"]:
		row.add_theme_stylebox_override(state, normal)
	for state in ["hover", "pressed", "hover_pressed"]:
		row.add_theme_stylebox_override(state, hover if on_pressed.is_valid() else normal)
	if on_pressed.is_valid():
		row.pressed.connect(on_pressed)
	else:
		row.mouse_default_cursor_shape = Control.CURSOR_ARROW
	var icon := TextureRect.new()
	icon.texture = TexturePacks.icon(pack)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_SCALE
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.position = Vector2(2, 2) * P
	icon.size = Vector2(PACK_ICON, PACK_ICON)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var button_box := HBoxContainer.new()
	button_box.add_theme_constant_override("separation", 2 * P)
	var buttons_width := 0
	for button in buttons:
		button.custom_minimum_size = Vector2(ROW_HEIGHT, ROW_HEIGHT)
		button_box.add_child(button)
		buttons_width += ROW_HEIGHT + 2 * P
	if not buttons.is_empty():
		button_box.anchor_left = 1.0
		button_box.anchor_right = 1.0
		button_box.anchor_top = 0.5
		button_box.anchor_bottom = 0.5
		button_box.offset_left = -(buttons_width + P)
		button_box.offset_right = -3 * P
		button_box.offset_top = -ROW_HEIGHT / 2.0
		button_box.offset_bottom = ROW_HEIGHT / 2.0
		row.add_child(button_box)
	var name_label := Label.new()
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_label.text = prefix + (Lang.t("Default") if pack == "" else pack)
	name_label.position = Vector2(PACK_ICON + 6 * P, 2 * P)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var about := RichTextLabel.new()
	about.bbcode_enabled = true
	about.fit_content = true
	about.scroll_active = false
	about.autowrap_mode = TextServer.AUTOWRAP_OFF
	about.clip_contents = true
	about.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	about.add_theme_color_override("default_color", DIM_TEXT)
	about.add_theme_font_override("normal_font", get_theme_font("font", "Label"))
	about.add_theme_font_size_override("normal_font_size", get_theme_font_size("font_size", "Label"))
	var text := TexturePacks.description(pack) if pack != "" else Lang.t("The default look of Voxel Engine")
	about.text = _pack_colors(text)
	about.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(about)
	# Placed when the row has its width (the text up to the buttons).
	row.resized.connect(func() -> void:
		var right := row.size.x - (buttons_width + 4 * P if not buttons.is_empty() else 2 * P)
		name_label.size = Vector2(right - name_label.position.x, name_label.get_minimum_size().y)
		about.position = Vector2(name_label.position.x, name_label.position.y + name_label.size.y)
		about.size = Vector2(right - about.position.x, row.size.y - about.position.y - P))
	return row


## A pack's description with Beta's colour codes turned into colours
## (§0-§f; §r back to the plain colour; §k-§o and unknown ones dropped).
static func _pack_colors(text: String) -> String:
	var out := ""
	var open := false
	var i := 0
	while i < text.length():
		var c := text[i]
		if c == "§" and i + 1 < text.length():
			var code := text[i + 1].to_lower()
			if open:
				out += "[/color]"
				open = false
			if PACK_COLORS.has(code):
				out += "[color=#%s]" % PACK_COLORS[code]
				open = true
			i += 2
			continue
		out += "[lb]" if c == "[" else c
		i += 1
	if open:
		out += "[/color]"
	return out


## The languages, the current one marked; a click switches at once.
func _language_list() -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2 * P)
	var current: int = Settings.get_value("language")
	for i in Lang.all().size():
		var language_name: String = Lang.all()[i][1]
		var button := _wide_button(("> %s <" % language_name) if i == current else language_name, func() -> void:
			Settings.set_value("language", i)
			menu.replace(OptionsScreen.new("language"))) # rebuilt in the new language
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		column.add_child(button)
	return column


func _wide_button(text: String, on_pressed: Callable) -> Button:
	var button := _make_button(text, on_pressed)
	button.custom_minimum_size.y = ROW_HEIGHT
	return button


func _group_header(group_name: String, content: Control) -> Control:
	var header := GroupHeader.new()
	header.text = group_name
	header.folded = not content.visible
	header.custom_minimum_size.y = HEADER_HEIGHT
	header.pressed.connect(func() -> void:
		content.visible = not content.visible
		header.folded = not content.visible
		_folded[group_name] = header.folded
		header.queue_redraw())
	return header


# --- Sidebar -------------------------------------------------------------------

func _category_button(id: String, text: String, icon_name: String) -> Button:
	var button := Button.new()
	button.text = text
	button.icon = _category_icon(icon_name)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", ICON_SIZE)
	button.add_theme_constant_override("h_separation", 4 * P)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = ROW_HEIGHT
	button.pressed.connect(func() -> void: show_category(id))
	_sidebar_buttons[id] = button
	return button


## Selected: white text on a dark framed box; others gray, yellow on hover.
func _style_category_button(button: Button, selected: bool) -> void:
	var box := StyleBoxFlat.new()
	box.set_content_margin_all(2 * P)
	box.content_margin_left = 3 * P
	if selected:
		box.bg_color = Color(0, 0, 0, 0.45)
		box.border_color = Color(1, 1, 1, 0.6)
		box.set_border_width_all(P)
	else:
		box.bg_color = Color(0, 0, 0, 0)
	var hover := box.duplicate() as StyleBoxFlat
	if not selected:
		hover.bg_color = Color(1, 1, 1, 0.08)
	for state in ["normal", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, box)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("hover_pressed", hover)
	var color := UiTheme.TITLE_COLOR if selected else DIM_TEXT
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_pressed_color", color)
	button.add_theme_color_override("font_hover_color", UiTheme.TITLE_COLOR if selected else UiTheme.HOVER_TEXT_COLOR)


## A category's picture: a block or item icon like in the inventory, or the
## player's face (with the hat layer).
func _category_icon(icon_name: String) -> Texture2D:
	if icon_name == "@head":
		var skin := PlayerProfile.skin_texture()
		if skin == null:
			return null
		var image := skin.get_image()
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		var face := image.get_region(Rect2i(8, 8, 8, 8))
		face.blend_rect(image, Rect2i(40, 8, 8, 8), Vector2i.ZERO)
		return ImageTexture.create_from_image(face)
	if not Items.has_name(icon_name):
		return null
	return BlockIcons.get_icon(Items.id_of(icon_name))


## The small "reset" arrow (white; tinted by the button's icon colors).
static func _make_reset_icon() -> Texture2D:
	const SHAPE := [
		"X.XXX..",
		"XX...X.",
		"XXX...X",
		"......X",
		"X.....X",
		".X...X.",
		"..XXX..",
	]
	var image := Image.create(SHAPE[0].length() * P, SHAPE.size() * P, false, Image.FORMAT_RGBA8)
	for y in SHAPE.size():
		for x in (SHAPE[y] as String).length():
			if SHAPE[y][x] == "X":
				image.fill_rect(Rect2i(x * P, y * P, P, P), Color.WHITE)
	return ImageTexture.create_from_image(image)


## A setting's row: the name on the left, the control on the right, the
## reset arrow before it and a thin line between.
class SettingRow:
	extends Container

	const P := UiTheme.PIXEL
	const GAP := 4 * P
	const RESET_SLOT := 12 * P
	## The control's width: wide, or less in a narrow list.
	const CONTROL_WIDTH := 110 * P
	const NARROW_CONTROL_WIDTH := 76 * P

	var label: Label
	var reset: Button
	var control: Control

	func _notification(what: int) -> void:
		if what == NOTIFICATION_SORT_CHILDREN:
			_arrange()
			queue_redraw()

	func _get_minimum_size() -> Vector2:
		return Vector2(0, UiTheme.BUTTON_HEIGHT)

	func _arrange() -> void:
		var h := size.y
		var width := CONTROL_WIDTH if size.x >= 260 * P else NARROW_CONTROL_WIDTH
		var control_x := size.x - width
		fit_child_in_rect(control, Rect2(control_x, 0, width, h))
		if reset:
			var icon := reset.get_combined_minimum_size()
			fit_child_in_rect(reset, Rect2(control_x - RESET_SLOT - P, (h - icon.y) / 2.0, RESET_SLOT, icon.y))
		var room := control_x - RESET_SLOT - GAP * 2
		var text_width := label.get_theme_font("font").get_string_size(tr(label.text),
			HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x + P * 2
		fit_child_in_rect(label, Rect2(0, 0, minf(text_width, room), h))
		if text_width > room:
			label.tooltip_text = label.text
		set_meta("line", Vector2(minf(text_width, room) + GAP, control_x - RESET_SLOT - GAP))

	func _draw() -> void:
		var line: Vector2 = get_meta("line", Vector2.ZERO)
		if line.y - line.x > P * 2:
			draw_rect(Rect2(line.x, floorf(size.y / 2.0), line.y - line.x, P), OptionsScreen.LINE_COLOR)


## A group's header: a small triangle (down when open, right when folded)
## and the name; a click folds the group.
class GroupHeader:
	extends Button

	var folded := false

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		var box := StyleBoxEmpty.new()
		box.content_margin_left = 10 * UiTheme.PIXEL
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			add_theme_stylebox_override(state, box)
		add_theme_color_override("font_color", OptionsScreen.DIM_TEXT)

	func _draw() -> void:
		var p := float(UiTheme.PIXEL)
		var c := Vector2(4 * p, floorf(size.y / 2.0))
		var color := UiTheme.HOVER_TEXT_COLOR if is_hovered() else OptionsScreen.DIM_TEXT
		var points: PackedVector2Array
		if folded:
			points = [c + Vector2(-p, -3 * p), c + Vector2(2 * p, 0), c + Vector2(-p, 3 * p)]
		else:
			points = [c + Vector2(-3 * p, -p), c + Vector2(3 * p, -p), c + Vector2(0, 2 * p)]
		draw_colored_polygon(points, color)
