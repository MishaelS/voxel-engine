class_name InventoryScreen
extends Control
## Inventory windows like the classic game:
## - Inventory (E): survival (container0.png) with armor slots, a 2x2
##   crafting grid and the player turning toward the mouse
##   (InventoryPlayerView), creative (gui/inventory_creative.png): a
##   catalog of every block and item, 8 x 9, scrolled by the wheel or its
##   scrollbar, and the hotbar; in creative two tabs left of the window
##   switch between the catalog and the survival inventory (armor, the 2x2
##   crafting grid), the last one chosen opening next time;
## - Crafting table (container1.png): a 3x3 crafting grid;
## - Chest (container3.png): its 27 slots; large chest (container4.png): the
##   two halves' 27 slots each, the left half on top;
## - Dispenser (container/dispenser.png): its 9 slots in a 3x3 square;
## - Furnace (container2.png): input, fuel and output with the fire and
##   the cooking arrow.
## Each shows the player's inventory and hotbar below.
##
## Mouse, like Minecraft Java's container screens:
## - LMB: pick up / put down / swap a stack; RMB: pick up half, put one;
## - dragging a held stack over slots: LMB splits it evenly between them
##   (the rest stays held), RMB puts one into each, MMB (creative) fills
##   each with a full stack; the split is previewed while dragging;
## - Shift + LMB: move a stack to the other part of the window (inventory:
##   hotbar <-> main; chest <-> inventory; furnace: into input or fuel;
##   result: craft all); keeping Shift + LMB down and moving over slots
##   moves each of them; Shift + double click moves every stack of that
##   item in the same part;
## - double click with a held stack: gathers that item from every slot
##   into it, up to a full stack (not from the crafting result);
## - MMB (creative): a full stack of the slot's item;
## - 1-9 over a slot: swap it with that hotbar slot; Q over a slot: throw
##   one item out (Ctrl+Q the stack) - both with nothing held, like Java;
## - clicking outside the window throws the held stack (RMB one item);
## - catalog: LMB takes a full stack, RMB one more; clicking it while
##   holding something deletes what is held; the mouse wheel scrolls it,
##   or dragging (clicking) its scrollbar.
## Phone control mode (GameInput.touch), like the mobile game: the window is
## drawn larger and has a close button; a tap on a slot is the left click
## (take / put / swap the stack), a long tap the right one (take half, put
## one); a tap outside the window throws what is held. No wheel, no hover
## and no other mouse button is needed.
## Closing returns what is held and what is in the crafting grid to the
## inventory (what does not fit is thrown out).

## The window closed (Net: a container's viewer is gone).
signal closed

enum Mode { INVENTORY, CRAFTING_TABLE, CHEST, FURNACE, LARGE_CHEST, DISPENSER }
enum Kind { INVENTORY, CRAFT, RESULT, CATALOG, ARMOR, CONTAINER, OUTPUT }

const P := UiTheme.PIXEL
const CATALOG_COLUMNS := 8
const CATALOG_ROWS := 9
## The creative window's scrollbar (container5.png): its track and the
## thumb's picture (in the texture's top right corner), in texture pixels.
const SCROLL_TRACK := Rect2i(156, 18, 12, 160)
## The catalog's grid (window pixels): its slots scroll through it smoothly,
## cut off at its edges.
const CATALOG_GRID := Rect2i(7, 17, 144, 162)
## How fast the catalog glides to where it is scrolled (higher: sooner).
const SCROLL_EASE := 18.0
const SCROLL_THUMB := Rect2i(176, 0, 12, 15)
const CREATIVE_WINDOW := Rect2i(0, 0, 176, 208)
## The creative window's hotbar (texture pixels from the top).
const CREATIVE_HOTBAR_Y := 184
## Creative: the catalog shown (true) or the survival inventory (the tabs).
static var creative_catalog := true
const TITLE_COLOR := Color("404040")
const TOOLTIP_BACKGROUND := Color(0.063, 0.0, 0.063, 0.94)
const TOOLTIP_BORDER := Color(0.31, 0.0, 1.0, 0.31)
## Two presses on one slot closer than this are a double click (Java's 250 ms).
const DOUBLE_CLICK_MS := 250
## The white overlay over the hovered and dragged-over slots.
const HIGHLIGHT_COLOR := Color(1, 1, 1, 0.5)

@export var player: Player

var _open := false
## An inventory window is open (Gamepad's hints).
static var showing := false
var _mode := Mode.INVENTORY
var _creative := false
var _window: TextureRect
var _slots: Array[Dictionary] = [] # {kind, index, pos: Vector2i, view}
var _hover := -1
var _highlight: ColorRect
var _held: ItemSlotView
var _held_id := Blocks.AIR
var _held_count := 0
var _held_damage := 0
var _tooltip: PanelContainer
var _tooltip_lines: VBoxContainer
## The left Ctrl is held: the tooltip says what the item does (ItemInfo).
var _details := false
var _last_point := Vector2.ZERO
var _craft_width := 2
var _craft := Inventory.new(9)
var _catalog := PackedInt32Array()
## The catalog's first row shown (whole rows) and, smooth, where it is now
## and where it glides to (rows, fractions too).
var _scroll := 0
var _scroll_pos := 0.0
var _scroll_target := 0.0
var _catalog_clip: Control
var _thumb: TextureRect
var _dragging_scroll := false
## The chest's or furnace's block entity (VoxelWorld.block_entity).
var _entity := {}
var _container: Inventory
## Every container inventory shown (both halves of a large chest).
var _containers: Array[Inventory] = []
var _flame: Control
var _arrow: Control
## The mouse button spreading the held stack over slots (Java's "quick
## craft"), MOUSE_BUTTON_NONE when not dragging. Nothing changes until it
## is released; until then the split is only shown.
var _drag_button := MOUSE_BUTTON_NONE
## Indices into _slots that the drag has passed over, in order.
var _drag_slots: Array[int] = []
## The slot the drag was pressed on: clicked normally if no slot took part.
var _drag_press := -1
var _drag_marks: Array[ColorRect] = []
## Shift + LMB is held: every slot the mouse passes is quick-moved once.
var _shift_dragging := false
var _shift_visited: Array[int] = []
## For double clicks: the last left press's slot and time, and the item the
## last shift-click moved (Shift + double click moves all like it).
var _last_click_slot := -1
var _last_click_time := -DOUBLE_CLICK_MS
var _last_quick_id := Blocks.AIR
## Phone: a finger is down on a slot (or outside: -1) since _touch_time and
## has not acted yet (NO_TOUCH: none); held LONG_TAP_MS it is a long tap.
const NO_TOUCH := -2
const LONG_TAP_MS := 350
## Phone: the window is drawn up to this much larger (what fits).
const TOUCH_SCALE := 1.5
var _touch_slot := NO_TOUCH
var _touch_time := 0
var _touch_point := Vector2.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_catalog = Items.catalog()
	if player:
		player.inventory.changed.connect(_refresh)
	Settings.gui_rescaled.connect(func(_factor: float) -> void:
		if _open:
			_refresh.call_deferred())


func is_open() -> bool:
	return _open


## The player's inventory (E).
func open() -> void:
	_open_mode(Mode.INVENTORY)


func open_crafting_table() -> void:
	_open_mode(Mode.CRAFTING_TABLE)


## A chest or furnace: its block entity (VoxelWorld.block_entity).
func open_container(entity: Dictionary) -> void:
	if entity.is_empty():
		return
	_entity = entity
	_container = entity.inventory
	_containers = [_container]
	_container.changed.connect(_refresh)
	_open_mode({"furnace": Mode.FURNACE, "dispenser": Mode.DISPENSER}.get(entity.type, Mode.CHEST))


## A large chest: the block entities of its left and right halves.
func open_large_chest(left: Dictionary, right: Dictionary) -> void:
	if left.is_empty() or right.is_empty():
		return
	_entity = left
	_container = left.inventory
	_containers = [left.inventory, right.inventory]
	for inventory in _containers:
		inventory.changed.connect(_refresh)
	_open_mode(Mode.LARGE_CHEST)


func _open_mode(mode: Mode) -> void:
	if _open or player == null or player.dead:
		return
	_open = true
	showing = true
	_mode = mode
	_creative = player.is_creative() and mode == Mode.INVENTORY and creative_catalog
	if mode == Mode.INVENTORY:
		Stats.grant("openInventory")
	_craft_width = 3 if mode == Mode.CRAFTING_TABLE else 2
	_build()
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	GameInput.lock()
	GameInput.capture(false)
	_refresh()


## Creative: two tabs left of the window, the catalog's (a grass block)
## and the survival inventory's (a chest); the one shown is pressed.
func _add_creative_tabs() -> void:
	var tabs := [[true, "grass_plains", Lang.t("Creative")], [false, "chest", Lang.t("Inventory")]]
	for k in tabs.size():
		var catalog: bool = tabs[k][0]
		var tab := Button.new()
		tab.focus_mode = Control.FOCUS_NONE
		tab.toggle_mode = true
		tab.button_pressed = catalog == _creative
		tab.tooltip_text = tabs[k][2]
		tab.size = Vector2(24, 24) * P
		# gui.png's tabs: darker, lighter under the mouse, the one shown
		# like the window.
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var box := StyleBoxTexture.new()
			box.texture = UiTheme.gui_texture({"hover": "creative_tab_hover.png", "pressed": "creative_tab_selected.png",
				"hover_pressed": "creative_tab_selected.png"}.get(state, "creative_tab.png"))
			tab.add_theme_stylebox_override(state, box)
		tab.position = Vector2(-26, 4 + k * 26) * P
		tab.mouse_filter = Control.MOUSE_FILTER_STOP
		var icon := ItemSlotView.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.position = Vector2(4, 4) * P
		tab.add_child(icon)
		icon.set_item(Blocks.id_of(tabs[k][1]), 1, false)
		tab.pressed.connect(func() -> void: _show_catalog(catalog))
		_window.add_child(tab)


## Switches the creative window between the catalog and the survival
## inventory (what is in the crafting grid goes back to the inventory; the
## held stack stays held).
func _show_catalog(catalog: bool) -> void:
	creative_catalog = catalog
	if _creative == catalog:
		_build()
		_refresh()
		return
	for i in _craft.size():
		_give(_craft.id_at(i), _craft.count_at(i), _craft.damage_at(i))
	_craft.clear()
	_creative = catalog
	_build()
	_refresh()


func close() -> void:
	_details = false
	if not _open:
		return
	if _mode == Mode.CHEST or _mode == Mode.LARGE_CHEST:
		Sounds.play("chest/close", null, 0.5, randf() * 0.1 + 0.9)
	# Nothing is lost: the held stack and the crafting grid go back.
	_give(_held_id, _held_count, _held_damage)
	_held_id = Blocks.AIR
	_held_count = 0
	_held_damage = 0
	for i in _craft.size():
		_give(_craft.id_at(i), _craft.count_at(i), _craft.damage_at(i))
	_craft.clear()
	for inventory in _containers:
		if inventory.changed.is_connected(_refresh):
			inventory.changed.disconnect(_refresh)
	_containers.clear()
	_container = null
	_entity = {}
	_reset_drags()
	_touch_slot = NO_TOUCH
	_open = false
	showing = false
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameInput.unlock()
	GameInput.capture(true)
	closed.emit()


## Back into the inventory; what does not fit is thrown out.
func _give(id: int, count: int, damage: int = 0) -> void:
	if id != Blocks.AIR and count > 0:
		var left := player.inventory.add(id, count, damage)
		if left > 0:
			player.throw_items(id, left, damage)


## Takes up to `count` of item `id` off the cursor (a network game's host
## took back items another player got first, Net._take_back). Returns how
## many it took.
func take_from_cursor(id: int, count: int) -> int:
	if _held_id != id or _held_count <= 0:
		return 0
	var taken := mini(count, _held_count)
	_held_count -= taken
	_clear_held_if_empty()
	if _open:
		_refresh()
	return taken


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and (event as InputEventKey).keycode == KEY_CTRL and not event.echo:
		# Only the left Ctrl, like the user asked (the right one stays free).
		var key := event as InputEventKey
		if key.location == KEY_LOCATION_LEFT or not key.pressed:
			_details = key.pressed
			_update_hover(_last_point)
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
		return
	# Java only throws or swaps with an empty cursor (and not mid-drag).
	if event is InputEventKey and event.pressed and not event.echo and _hover >= 0 \
			and _held_count == 0 and _drag_button == MOUSE_BUTTON_NONE:
		if event.is_action_pressed("drop_item"):
			_throw_from_slot(_slots[_hover], event is InputEventWithModifiers and (event.ctrl_pressed or event.meta_pressed))
			get_viewport().set_input_as_handled()
			return
		for i in Inventory.HOTBAR_SIZE:
			if event.is_action_pressed("hotbar_%d" % (i + 1)):
				_swap_with_hotbar(_slots[_hover], i)
				get_viewport().set_input_as_handled()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not _open and event.is_action_pressed("inventory") and not GameInput.is_blocked():
		open()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _open and _mode == Mode.FURNACE:
		_update_furnace_progress()
	if _open and _creative and _catalog_clip and _scroll_pos != _scroll_target:
		# Gliding to where it was scrolled, slower as it gets there.
		_scroll_pos = lerpf(_scroll_pos, _scroll_target, 1.0 - exp(-SCROLL_EASE * _delta))
		if absf(_scroll_target - _scroll_pos) < 0.002:
			_scroll_pos = _scroll_target
		_apply_scroll()
	if _open and _touch_slot != NO_TOUCH and Time.get_ticks_msec() - _touch_time >= LONG_TAP_MS:
		_touch_tap(true)


# --- Layout -----------------------------------------------------------------------

func _build() -> void:
	for child in get_children():
		child.queue_free()
	_slots.clear()
	_hover = -1
	_flame = null
	_thumb = null
	_catalog_clip = null
	_dragging_scroll = false
	_arrow = null
	_reset_drags()
	_drag_marks.clear()

	add_child(UiTheme.blur_rect()) # the world behind is slightly blurred
	var dim := ColorRect.new()
	dim.color = Color(0.06, 0.06, 0.08, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var texture := "container/container0.png"
	if _creative:
		texture = "container/container5.png"
	elif _mode == Mode.CRAFTING_TABLE:
		texture = "container/container1.png"
	elif _mode == Mode.FURNACE:
		texture = "container/container2.png"
	elif _mode == Mode.CHEST:
		texture = "container/container3.png"
	elif _mode == Mode.DISPENSER:
		texture = "container/dispenser.png"
	elif _mode == Mode.LARGE_CHEST:
		texture = "container/container4.png"
	_window = TextureRect.new()
	_window.texture = UiTheme.gui_texture(texture)
	var thumb_texture: AtlasTexture
	if _creative:
		# The window is the left part; the scrollbar's thumb is drawn beside it.
		var whole := _window.texture
		var window_part := AtlasTexture.new()
		window_part.atlas = whole
		window_part.region = Rect2(Rect2i(CREATIVE_WINDOW.position * P, CREATIVE_WINDOW.size * P))
		_window.texture = window_part
		thumb_texture = AtlasTexture.new()
		thumb_texture.atlas = whole
		thumb_texture.region = Rect2(Rect2i(SCROLL_THUMB.position * P, SCROLL_THUMB.size * P))
	_window.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_window.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var window_size := _window.texture.get_size() # gui_texture is already PIXEL-scaled
	_window.set_anchors_preset(Control.PRESET_CENTER)
	_window.offset_left = -roundf(window_size.x / 2.0)
	_window.offset_top = -roundf(window_size.y / 2.0)
	_window.offset_right = _window.offset_left + window_size.x
	_window.offset_bottom = _window.offset_top + window_size.y
	add_child(_window)
	if _mode == Mode.INVENTORY and player.is_creative():
		_add_creative_tabs()
	if GameInput.touch:
		# Larger for fingers, as far as the screen has room.
		var room := minf(size.x / (window_size.x + 36 * P), size.y / window_size.y) * 0.97
		_window.pivot_offset = window_size / 2.0
		_window.scale = Vector2.ONE * clampf(room, 1.0, TOUCH_SCALE)
		var close_button := Button.new()
		close_button.text = "X"
		close_button.focus_mode = Control.FOCUS_NONE
		# Left of the window: the top right is where achievements show.
		close_button.position = Vector2(-18 * P, 0)
		close_button.size = Vector2(16, 16) * P
		close_button.pressed.connect(close)
		_window.add_child(close_button)

	var main_y := 84
	var hotbar_y := 142
	match _mode:
		Mode.INVENTORY:
			if _creative:
				main_y = -1 # only the hotbar
				hotbar_y = CREATIVE_HOTBAR_Y
				_title("Creative", Vector2(8, 6))
				# A row more than fits, moved by the fraction scrolled and cut
				# off at the grid's edges: the catalog glides.
				_catalog_clip = Control.new()
				_catalog_clip.clip_contents = true
				_catalog_clip.position = Vector2(CATALOG_GRID.position) * P
				_catalog_clip.size = Vector2(CATALOG_GRID.size) * P
				_catalog_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_window.add_child(_catalog_clip)
				# Its slots' frames move with them (one cut from the window's
				# picture, behind each slot).
				var frame := AtlasTexture.new()
				frame.atlas = _window.texture
				frame.region = Rect2(Vector2(CATALOG_GRID.position) * P, Vector2(18, 18) * P)
				for i in CATALOG_COLUMNS * (CATALOG_ROWS + 1):
					var back := TextureRect.new()
					back.texture = frame
					back.mouse_filter = Control.MOUSE_FILTER_IGNORE
					back.name = "Frame%d" % i
					_catalog_clip.add_child(back)
				for i in CATALOG_COLUMNS * (CATALOG_ROWS + 1):
					_add_slot(Kind.CATALOG, i, Vector2i(8 + (i % CATALOG_COLUMNS) * 18, 18 + (i / CATALOG_COLUMNS) * 18),
						null, _catalog_clip)
				_thumb = TextureRect.new()
				_thumb.texture = thumb_texture
				_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_window.add_child(_thumb)
				_scroll_target = clampf(_scroll_target, 0.0, _max_scroll())
				_scroll_pos = clampf(_scroll_pos, 0.0, _max_scroll())
				_scroll = floori(_scroll_pos)
				_layout_catalog()
			else:
				# Beta 1.7.3's inventory.png (ContainerPlayer's slots), the
				# player standing in its black box under them.
				var model := InventoryPlayerView.new()
				model.player = player
				_window.add_child(model)
				_title("Crafting", Vector2(86, 16))
				for i in 4:
					_add_slot(Kind.ARMOR, i, Vector2i(8, 8 + i * 18))
					# The empty slot's outline: items.png's last column, as in Beta.
					var outline := AtlasTexture.new()
					outline.atlas = TexturePacks.load_texture(Items.ICONS_PATH)
					outline.region = Rect2(240, i * 16, 16, 16)
					(_slots[-1].view as ItemSlotView).empty_icon = outline
				for i in 4:
					_add_slot(Kind.CRAFT, i, Vector2i(88 + (i % 2) * 18, 26 + (i / 2) * 18))
				_add_slot(Kind.RESULT, 0, Vector2i(144, 36))
		Mode.CRAFTING_TABLE:
			_title("Crafting", Vector2(28, 6))
			_title("Inventory", Vector2(8, 72))
			for i in 9:
				_add_slot(Kind.CRAFT, i, Vector2i(30 + (i % 3) * 18, 17 + (i / 3) * 18))
			_add_slot(Kind.RESULT, 0, Vector2i(124, 35))
		Mode.CHEST:
			main_y = 85
			hotbar_y = 143
			_title("Chest", Vector2(8, 6))
			_title("Inventory", Vector2(8, 74))
			for i in VoxelWorld.CHEST_SIZE:
				_add_slot(Kind.CONTAINER, i, Vector2i(8 + (i % 9) * 18, 18 + (i / 9) * 18), _container)
		Mode.DISPENSER:
			_title("Dispenser", Vector2(60, 6))
			_title("Inventory", Vector2(8, 72))
			for i in 9:
				_add_slot(Kind.CONTAINER, i, Vector2i(62 + (i % 3) * 18, 17 + (i / 3) * 18), _container)
		Mode.LARGE_CHEST:
			main_y = 139 # Beta: (rows - 4) * 18 + 103
			hotbar_y = 197
			_title("Large Chest", Vector2(8, 6))
			_title("Inventory", Vector2(8, 128))
			for i in VoxelWorld.CHEST_SIZE * 2:
				_add_slot(Kind.CONTAINER, i % VoxelWorld.CHEST_SIZE, Vector2i(8 + (i % 9) * 18, 18 + (i / 9) * 18),
					_containers[i / VoxelWorld.CHEST_SIZE])
		Mode.FURNACE:
			_title("Furnace", Vector2(60, 6))
			_title("Inventory", Vector2(8, 72))
			_add_slot(Kind.CONTAINER, 0, Vector2i(56, 17))
			_add_slot(Kind.CONTAINER, 1, Vector2i(56, 53))
			_add_slot(Kind.OUTPUT, 2, Vector2i(116, 35))
			_flame = _progress_clip("container/fuelProgress.png", Vector2i(56, 36))
			_arrow = _progress_clip("container/smeltingProgress.png", Vector2i(79, 34))
	for i in (27 if main_y >= 0 else 0):
		_add_slot(Kind.INVENTORY, Inventory.HOTBAR_SIZE + i, Vector2i(8 + (i % 9) * 18, main_y + (i / 9) * 18))
	for i in Inventory.HOTBAR_SIZE:
		_add_slot(Kind.INVENTORY, i, Vector2i(8 + i * 18, hotbar_y))

	_highlight = ColorRect.new()
	_highlight.color = HIGHLIGHT_COLOR
	_highlight.size = Vector2(16, 16) * P
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.visible = false
	_window.add_child(_highlight)

	_held = ItemSlotView.new()
	_held.visible = false
	_held.scale = _window.scale
	add_child(_held)

	_tooltip = PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = TOOLTIP_BACKGROUND
	box.border_color = TOOLTIP_BORDER
	box.set_border_width_all(P)
	box.set_content_margin_all(2 * P)
	box.content_margin_top = P
	_tooltip.add_theme_stylebox_override("panel", box)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	_tooltip_lines = VBoxContainer.new()
	_tooltip_lines.add_theme_constant_override("separation", 0)
	_tooltip_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.add_child(_tooltip_lines)
	add_child(_tooltip)


func _title(text: String, pos: Vector2) -> void:
	var label := Label.new()
	label.text = text
	label.position = pos * P
	label.add_theme_color_override("font_color", TITLE_COLOR)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window.add_child(label)


func _add_slot(kind: Kind, index: int, pos: Vector2i, inventory: Inventory = null, parent: Control = null) -> void:
	var view := ItemSlotView.new()
	view.position = Vector2(pos) * P - (parent.position if parent else Vector2.ZERO)
	(parent if parent else _window).add_child(view)
	_slots.append({"kind": kind, "index": index, "pos": pos, "view": view, "inventory": inventory})


## A progress picture (furnace fire / arrow) shown through a clipping box.
func _progress_clip(path: String, pos: Vector2i) -> Control:
	var clip := Control.new()
	clip.clip_contents = true
	clip.position = Vector2(pos) * P
	clip.size = Vector2.ZERO
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picture := TextureRect.new()
	picture.texture = UiTheme.gui_texture(path)
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.name = "Picture"
	clip.add_child(picture)
	_window.add_child(clip)
	return clip


## The fire burns down from the top; the arrow fills from the left, like
## the classic game.
func _update_furnace_progress() -> void:
	if _flame == null or _entity.is_empty():
		return
	var burn: int = _entity.get("burn", 0)
	var total: int = maxi(_entity.get("burn_total", 0), 1)
	var flame_height := 0
	if burn > 0:
		flame_height = burn * 12 / total + 2
	_flame.position = Vector2(56, 36 + 14 - flame_height) * P
	_flame.size = Vector2(14, flame_height) * P
	(_flame.get_node("Picture") as Control).position = Vector2(0, -(14 - flame_height)) * P
	var cook: int = _entity.get("cook", 0)
	_arrow.size = Vector2(cook * 24 / Smelting.COOK_TICKS + (1 if cook > 0 else 0), 17) * P


# --- Contents ------------------------------------------------------------------------

## The inventory behind a slot, or null (result, catalog).
func _inventory_of(slot: Dictionary) -> Inventory:
	if slot.inventory != null:
		return slot.inventory
	match slot.kind:
		Kind.INVENTORY:
			return player.inventory
		Kind.CRAFT:
			return _craft
		Kind.CONTAINER, Kind.OUTPUT:
			return _container
		Kind.ARMOR:
			return player.armor
	return null


## [id, count, damage] in a slot.
func _content(slot: Dictionary) -> Array:
	var inventory := _inventory_of(slot)
	if inventory:
		var index: int = slot.index
		return [inventory.id_at(index), inventory.count_at(index), inventory.damage_at(index)]
	match slot.kind:
		Kind.RESULT:
			var result := Crafting.result_of(_craft_grid(), _craft_width)
			return [result.id, result.count, 0] if not result.is_empty() else [Blocks.AIR, 0, 0]
		Kind.CATALOG:
			var i := _scroll * CATALOG_COLUMNS + int(slot.index)
			return [_catalog[i], 1, 0] if i < _catalog.size() else [Blocks.AIR, 0, 0]
	return [Blocks.AIR, 0, 0]


func _put(slot: Dictionary, id: int, count: int, damage: int = 0) -> void:
	var inventory := _inventory_of(slot)
	if inventory:
		inventory.set_slot(slot.index, id, count, damage)
		_refresh()


func _craft_grid() -> PackedInt32Array:
	var grid := PackedInt32Array()
	for i in _craft_width * _craft_width:
		grid.append(_craft.id_at(i))
	return grid


func _refresh() -> void:
	if not _open:
		return
	# While dragging, the slots and the cursor show the split to come.
	var plan := _drag_plan()
	var planned: Dictionary = plan.counts
	for i in _slots.size():
		var slot := _slots[i]
		var content := _content(slot)
		if planned.has(i):
			content = [_held_id, planned[i], _held_damage]
		(slot.view as ItemSlotView).set_item(content[0], content[1], slot.kind != Kind.CATALOG, content[2])
		(slot.view as ItemSlotView).locked = _locked(slot)
	var held_count: int = plan.left
	_held.set_item(_held_id, held_count, true, _held_damage)
	_held.visible = held_count > 0
	_update_drag_marks(planned.keys())
	if _creative and _thumb:
		var room := SCROLL_TRACK.size.y - SCROLL_THUMB.size.y
		var t := _scroll_pos / float(_max_scroll()) if _max_scroll() > 0 else 0.0
		_thumb.position = Vector2(SCROLL_TRACK.position.x, SCROLL_TRACK.position.y + roundi(t * room)) * P
	# (Phone: where the finger last was; there is no mouse to ask)
	_update_hover(_last_point if GameInput.touch else get_local_mouse_position())


# --- Mouse ----------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if not _open:
		return
	if GameInput.touch:
		_touch_input(event)
		return
	if event is InputEventMouseMotion:
		if _dragging_scroll:
			_scroll_to(event.position)
		_update_hover(event.position)
		_drag_over(event.position, event.shift_pressed)
	elif event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging_scroll = false
			_shift_dragging = false
		if event.button_index == _drag_button:
			_finish_drag()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if _creative:
					var step := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
					_scroll_target = clampf(roundf(_scroll_target) + step, 0.0, _max_scroll())
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_press(event)
		accept_event()


## Phone: the finger (the mouse it emulates). Nothing happens on the press:
## lifted soon it was a tap, kept down a long tap (_process).
func _touch_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _dragging_scroll:
			_scroll_to(event.position)
		_update_hover(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_update_hover(event.position)
		if not event.pressed:
			_dragging_scroll = false
			if _touch_slot != NO_TOUCH:
				_touch_tap(false)
		elif _creative and _on_scrollbar(event.position):
			_dragging_scroll = true
			_scroll_to(event.position)
		else:
			_touch_slot = _slot_at(event.position)
			_touch_time = Time.get_ticks_msec()
			_touch_point = event.position
		accept_event()


## A tap (the left click) or a long tap (the right click) where the finger
## went down.
func _touch_tap(long: bool) -> void:
	var index := _touch_slot
	_touch_slot = NO_TOUCH
	if index >= 0:
		_click(_slots[index], long, false)
	elif _held_count > 0 and not _in_window(_touch_point):
		var thrown := 1 if long else _held_count
		player.throw_items(_held_id, thrown, _held_damage)
		_held_count -= thrown
		_clear_held_if_empty()
	_refresh()


## A point of this screen in the window's own coordinates (it may be drawn
## larger, see _build).
func _window_local(point: Vector2) -> Vector2:
	return _window.get_transform().affine_inverse() * point


func _in_window(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, _window.size).has_point(_window_local(point))


## A left, right or middle press.
func _press(event: InputEventMouseButton) -> void:
	if _drag_button != MOUSE_BUTTON_NONE:
		# Another button during a drag cancels it, like Java.
		_reset_drags()
		_refresh()
		return
	var button := event.button_index
	var right := button == MOUSE_BUTTON_RIGHT
	if _creative and button == MOUSE_BUTTON_LEFT and _on_scrollbar(event.position):
		_dragging_scroll = true
		_scroll_to(event.position)
		return
	var index := _slot_at(event.position)
	if index < 0:
		if _held_count > 0 and button != MOUSE_BUTTON_MIDDLE \
				and not _in_window(event.position):
			# Outside the window: throw the held stack (one with RMB).
			var thrown := 1 if right else _held_count
			player.throw_items(_held_id, thrown, _held_damage)
			_held_count -= thrown
			_clear_held_if_empty()
			_refresh()
		return
	var slot := _slots[index]
	var now := Time.get_ticks_msec()
	var double := button == MOUSE_BUTTON_LEFT and index == _last_click_slot and now - _last_click_time < DOUBLE_CLICK_MS
	if button == MOUSE_BUTTON_LEFT:
		_last_click_slot = index
		# A third quick press is a new first click, not another double.
		_last_click_time = -DOUBLE_CLICK_MS if double else now
	if button == MOUSE_BUTTON_MIDDLE:
		if not player.is_creative():
			return
		if _held_count == 0:
			_clone(slot)
		elif _draggable(slot):
			_start_drag(button, index)
	elif event.shift_pressed and button == MOUSE_BUTTON_LEFT:
		if double and _last_quick_id != Blocks.AIR:
			_move_all_like(slot, _last_quick_id)
		else:
			_last_quick_id = _content(slot)[0]
			_click(slot, false, true)
		_shift_dragging = true
		_shift_visited = [index]
	elif double and _held_count > 0 and slot.kind != Kind.RESULT and slot.kind != Kind.CATALOG:
		_collect()
	elif _held_count > 0 and _draggable(slot):
		_start_drag(button, index)
	else:
		_click(slot, right, event.shift_pressed)
	_refresh()


func _clear_held_if_empty() -> void:
	if _held_count <= 0:
		_held_id = Blocks.AIR
		_held_count = 0
		_held_damage = 0


# --- Dragging -------------------------------------------------------------------------

func _reset_drags() -> void:
	_drag_button = MOUSE_BUTTON_NONE
	_drag_slots.clear()
	_drag_press = -1
	_shift_dragging = false
	_shift_visited.clear()


## Slots a held stack can be spread over (not results, outputs or the
## catalog, whose clicks have their own rules).
func _draggable(slot: Dictionary) -> bool:
	return slot.kind in [Kind.INVENTORY, Kind.CRAFT, Kind.CONTAINER, Kind.ARMOR]


func _start_drag(button: MouseButton, index: int) -> void:
	_drag_button = button
	_drag_press = index
	_drag_slots.clear()
	if _drag_accepts(_slots[index]):
		_drag_slots.append(index)


## Whether the drag may put the held item into a slot: empty or the same
## item with room (MMB fills any of them), armor only of its kind.
func _drag_accepts(slot: Dictionary) -> bool:
	if not _draggable(slot) or _held_count == 0 or _locked(slot):
		return false
	if slot.kind == Kind.ARMOR and not _fits_armor(_held_id, slot.index):
		return false
	var content := _content(slot)
	if content[1] == 0:
		return true
	if content[0] != _held_id or content[2] != _held_damage:
		return false
	return _drag_button == MOUSE_BUTTON_MIDDLE or content[1] < Items.max_stack(_held_id)


func _drag_over(point: Vector2, shift: bool) -> void:
	var index := _slot_at(point)
	if index < 0:
		return
	if _shift_dragging and shift and not _shift_visited.has(index):
		_shift_visited.append(index)
		var slot := _slots[index]
		if slot.kind != Kind.RESULT and slot.kind != Kind.CATALOG and _content(slot)[1] > 0:
			_click(slot, false, true)
			_refresh()
	elif _drag_button != MOUSE_BUTTON_NONE and not _drag_slots.has(index) and _drag_accepts(_slots[index]):
		# LMB and RMB need at least one item for every slot.
		if _drag_button == MOUSE_BUTTON_MIDDLE or _drag_slots.size() < _held_count:
			_drag_slots.append(index)
			_refresh()


## What the drag would do: {counts: {slot index: new count}, left: what
## stays held}. LMB splits evenly, RMB gives one each, MMB a full stack
## each (creative, the held stack stays).
func _drag_plan() -> Dictionary:
	var counts := {}
	var left := _held_count
	if _drag_button == MOUSE_BUTTON_NONE or _drag_slots.is_empty():
		return {"counts": counts, "left": left}
	var stack := Items.max_stack(_held_id)
	var share := _held_count / _drag_slots.size()
	for i in _drag_slots:
		if not _drag_accepts(_slots[i]):
			continue # changed under the drag (Net)
		var have: int = _content(_slots[i])[1]
		var target := stack
		if _drag_button == MOUSE_BUTTON_LEFT:
			target = mini(have + share, stack)
		elif _drag_button == MOUSE_BUTTON_RIGHT:
			target = mini(have + 1, stack)
		if _drag_button != MOUSE_BUTTON_MIDDLE:
			left -= target - have
		counts[i] = target
	return {"counts": counts, "left": left}


## Release: the planned split happens; a drag over no slot is a plain click
## on the slot it started on (a swap, say).
func _finish_drag() -> void:
	var plan := _drag_plan()
	var button := _drag_button
	var press := _drag_press
	var empty := _drag_slots.is_empty()
	_reset_drags()
	if empty:
		if button != MOUSE_BUTTON_MIDDLE and press >= 0:
			_click(_slots[press], button == MOUSE_BUTTON_RIGHT, false)
	else:
		var counts: Dictionary = plan.counts
		var id := _held_id
		var damage := _held_damage
		_held_count = plan.left
		_clear_held_if_empty()
		for i: int in counts:
			_put(_slots[i], id, counts[i], damage)
	_refresh()


## The white overlay over each dragged-over slot.
func _update_drag_marks(indices: Array) -> void:
	while _drag_marks.size() < indices.size():
		var mark := ColorRect.new()
		mark.color = HIGHLIGHT_COLOR
		mark.size = Vector2(16, 16) * P
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_window.add_child(mark)
		_drag_marks.append(mark)
	for i in _drag_marks.size():
		_drag_marks[i].visible = i < indices.size() and indices[i] != _hover
		if i < indices.size():
			_drag_marks[i].position = Vector2(_slots[indices[i]].pos) * P


## Double click: the held stack gathers its item from every slot (partial
## stacks first, like Java), the crafting result and catalog left alone.
func _collect() -> void:
	var stack := Items.max_stack(_held_id)
	for full_pass in [false, true]:
		for slot in _slots:
			if _held_count >= stack:
				return
			if slot.kind == Kind.RESULT or slot.kind == Kind.CATALOG:
				continue
			var content := _content(slot)
			if content[1] == 0 or content[0] != _held_id or content[2] != _held_damage or (content[1] >= stack) != full_pass:
				continue
			var taken := mini(content[1], stack - _held_count)
			if slot.kind == Kind.OUTPUT:
				Stats.smelted(content[0], taken)
			_held_count += taken
			_put(slot, content[0], content[1] - taken, content[2])


## Shift + double click: every stack of `id` in the clicked slot's part of
## the window (a container, the grid, the hotbar or the main inventory) is
## quick-moved.
func _move_all_like(clicked: Dictionary, id: int) -> void:
	if clicked.kind == Kind.RESULT or clicked.kind == Kind.CATALOG:
		return
	# In the inventory window hotbar and main inventory trade places, so
	# they count as separate parts there.
	var split_hotbar: bool = clicked.kind == Kind.INVENTORY and _mode == Mode.INVENTORY
	var in_hotbar: bool = clicked.index < Inventory.HOTBAR_SIZE
	for slot in _slots:
		if slot.kind != clicked.kind or _content(slot)[0] != id:
			continue
		if split_hotbar and (int(slot.index) < Inventory.HOTBAR_SIZE) != in_hotbar:
			continue
		_click(slot, false, true)


## MMB in creative: a full stack of the slot's item on the cursor.
func _clone(slot: Dictionary) -> void:
	var content := _content(slot)
	if content[1] == 0:
		return
	_held_id = content[0]
	_held_count = Items.max_stack(content[0])
	_held_damage = content[2]


## Puts the catalog where it has glided to: its rows moved by the fraction,
## the items again when a whole row has gone by, the scrollbar, the slot
## under the mouse.
func _apply_scroll() -> void:
	if _scroll != floori(_scroll_pos):
		_scroll = floori(_scroll_pos)
		_layout_catalog()
		_refresh()
		return
	_layout_catalog()
	if _thumb:
		var room := SCROLL_TRACK.size.y - SCROLL_THUMB.size.y
		var t := _scroll_pos / float(_max_scroll()) if _max_scroll() > 0 else 0.0
		_thumb.position = Vector2(SCROLL_TRACK.position.x, SCROLL_TRACK.position.y + roundi(t * room)) * P
	_update_hover(_last_point if GameInput.touch else get_local_mouse_position())


func _layout_catalog() -> void:
	var shift := (_scroll_pos - floorf(_scroll_pos)) * 18.0
	for slot in _slots:
		if slot.kind != Kind.CATALOG:
			continue
		var index: int = slot.index
		var pos := Vector2(8 + (index % CATALOG_COLUMNS) * 18, 18 + (index / CATALOG_COLUMNS) * 18 - shift)
		slot.pos = pos
		var at := ((pos - Vector2(CATALOG_GRID.position)) * P).round()
		(slot.view as Control).position = at
		var back := _catalog_clip.get_node_or_null("Frame%d" % index) as Control
		if back:
			back.position = at - Vector2(P, P)


## How far the catalog scrolls (rows past the first page).
func _max_scroll() -> int:
	return maxi(ceili(_catalog.size() / float(CATALOG_COLUMNS)) - CATALOG_ROWS, 0)


func _on_scrollbar(point: Vector2) -> bool:
	var local := _window_local(point) / P
	return Rect2(SCROLL_TRACK).grow(1).has_point(local)


## Drags the scrollbar: the thumb's middle follows the mouse.
func _scroll_to(point: Vector2) -> void:
	var local_y := _window_local(point).y / P - SCROLL_TRACK.position.y - SCROLL_THUMB.size.y * 0.5
	var room := float(SCROLL_TRACK.size.y - SCROLL_THUMB.size.y)
	_scroll_target = clampf(local_y / room, 0.0, 1.0) * _max_scroll()


func _slot_at(point: Vector2) -> int:
	var local := _window_local(point) / P
	for i in _slots.size():
		var pos := Vector2(_slots[i].pos)
		if _slots[i].kind == Kind.CATALOG and not Rect2(CATALOG_GRID).has_point(local):
			continue # (cut off: not there)
		if local.x >= pos.x - 1 and local.x < pos.x + 17 and local.y >= pos.y - 1 and local.y < pos.y + 17:
			return i
	return -1


func _update_hover(point: Vector2) -> void:
	_last_point = point
	_held.position = point - Vector2(8, 8) * P * _held.scale
	if GameInput.touch:
		_held.position -= Vector2(5, 5) * P # lifted off the slot under the finger
	_hover = _slot_at(point)
	var slot: Dictionary = _slots[_hover] if _hover >= 0 else {}
	_highlight.visible = _hover >= 0
	var id := Blocks.AIR
	var damage := 0
	if _hover >= 0:
		# (A catalog slot half scrolled out: lit only where it shows.)
		var lit := Rect2(Vector2(slot.pos), Vector2(16, 16))
		if slot.kind == Kind.CATALOG:
			lit = lit.intersection(Rect2(CATALOG_GRID))
		_highlight.position = lit.position * P
		_highlight.size = lit.size * P
		var content := _content(slot)
		id = content[0]
		damage = content[2]
	_tooltip.visible = id != Blocks.AIR and _held_count == 0
	if _tooltip.visible:
		_fill_tooltip(ItemInfo.lines(id, damage, _details))
		_tooltip.reset_size()
		_tooltip.position = point + Vector2(12, -12) * P
	# The held stack is drawn above everything.
	move_child(_held, get_child_count() - 1)


## The tooltip's lines ([text, color]), reusing its labels.
func _fill_tooltip(lines: Array) -> void:
	while _tooltip_lines.get_child_count() < lines.size():
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tooltip_lines.add_child(label)
	for i in _tooltip_lines.get_child_count():
		var label := _tooltip_lines.get_child(i) as Label
		label.visible = i < lines.size()
		if label.visible:
			label.text = lines[i][0] if lines[i][0] != "" else " "
			label.add_theme_color_override("font_color", lines[i][1])
			# (an empty line is a short gap)
			label.custom_minimum_size.y = 0.0
			label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


## The hotbar slot of the hands that carry a chest or a furnace: nothing
## goes in or out (Inventory.locked).
func _locked(slot: Dictionary) -> bool:
	return slot.kind == Kind.INVENTORY and player != null and player.inventory.locked == int(slot.index)


func _click(slot: Dictionary, right: bool, shift: bool) -> void:
	if _locked(slot):
		return
	match slot.kind:
		Kind.ARMOR:
			# Only the right piece goes into each armor slot.
			if _held_count > 0 and not _fits_armor(_held_id, slot.index):
				return
			if shift:
				_quick_move(slot)
			else:
				_click_stack(slot, right)
		Kind.CATALOG:
			_click_catalog(slot, right, shift)
		Kind.RESULT:
			_click_result(shift)
		Kind.OUTPUT:
			_click_output(slot, shift)
		_:
			if shift:
				_quick_move(slot)
			elif not _click_quiver(slot, right):
				_click_stack(slot, right)


## A quiver (Quiver), like the modern game's bundle: arrows held over it go
## in (left click: all that fit, right: one); a quiver held, right-clicked on
## arrows, takes them in; right-clicking a quiver with nothing held takes
## arrows out (a stack). Returns whether the click was the quiver's.
func _click_quiver(slot: Dictionary, right: bool) -> bool:
	if _inventory_of(slot) == null:
		return false
	var content := _content(slot)
	var id: int = content[0]
	var count: int = content[1]
	var arrow := Items.id_of("arrow")
	if Quiver.is_quiver(id) and count > 0:
		var arrows := clampi(int(content[2]), 0, Quiver.CAPACITY)
		if _held_count > 0 and _held_id == arrow:
			var moved := mini(1 if right else _held_count, Quiver.CAPACITY - arrows)
			if moved > 0:
				_put(slot, id, 1, arrows + moved)
				_held_count -= moved
				if _held_count == 0:
					_held_id = Blocks.AIR
					_held_damage = 0
				_refresh()
				Sounds.play("random/pop", null, 0.2, 1.4)
			return true
		if _held_count == 0 and right and arrows > 0:
			var taken := mini(Quiver.TAKE_OUT, arrows)
			_held_id = arrow
			_held_count = taken
			_held_damage = 0
			_put(slot, id, 1, arrows - taken)
			Sounds.play("random/pop", null, 0.2, 1.0)
			return true
		return false
	if right and _held_count == 1 and Quiver.is_quiver(_held_id) and id == arrow and count > 0:
		var moved := mini(count, Quiver.CAPACITY - _held_damage)
		if moved > 0:
			_held_damage += moved
			_put(slot, arrow, count - moved, 0)
			Sounds.play("random/pop", null, 0.2, 1.4)
		return true
	return false


## The usual stack rules between the held stack and a slot.
func _click_stack(slot: Dictionary, right: bool) -> void:
	var content := _content(slot)
	var id: int = content[0]
	var count: int = content[1]
	var damage: int = content[2]
	if _held_count == 0:
		if count == 0:
			return
		var taken := (count + 1) / 2 if right else count
		_held_id = id
		_held_count = taken
		_held_damage = damage
		_put(slot, id, count - taken, damage)
	elif count == 0 or (id == _held_id and damage == _held_damage):
		var moved := 1 if right else _held_count
		moved = mini(moved, Items.max_stack(_held_id) - count)
		if moved <= 0:
			return
		_put(slot, _held_id, count + moved, _held_damage)
		_held_count -= moved
		if _held_count == 0:
			_held_id = Blocks.AIR
			_held_damage = 0
	else:
		_put(slot, _held_id, _held_count, _held_damage)
		_held_id = id
		_held_count = count
		_held_damage = damage


func _click_catalog(slot: Dictionary, right: bool, shift: bool) -> void:
	var id: int = _content(slot)[0]
	if id == Blocks.AIR:
		return
	var stack := Items.max_stack(id)
	if shift:
		player.inventory.add(id, stack)
	elif _held_count > 0 and not (right and _held_id == id):
		_held_id = Blocks.AIR # dropping onto the catalog deletes it
		_held_count = 0
		_held_damage = 0
	elif right:
		_held_id = id
		_held_count = mini(_held_count + 1, stack)
	else:
		_held_id = id
		_held_count = stack
		_held_damage = 0


func _click_result(shift: bool) -> void:
	var result := Crafting.result_of(_craft_grid(), _craft_width)
	while not result.is_empty():
		if shift:
			if player.inventory.room_for(result.id) < result.count:
				break
			player.inventory.add(result.id, result.count)
		else:
			if _held_count > 0 and (_held_id != result.id or _held_count + result.count > Items.max_stack(result.id)):
				return
			_held_id = result.id
			_held_count += result.count
			_held_damage = 0
		Stats.crafted(result.id, result.count)
		for i in _craft_width * _craft_width:
			if _craft.count_at(i) > 0:
				# Milk buckets leave their buckets (the cake), like the game.
				var container := Items.get_type(_craft.id_at(i)).container if not Items.is_block(_craft.id_at(i)) else ""
				if Items.name_of(_craft.id_at(i)) == "shears":
					_craft.wear(i) # the shears stay in the grid, a little worn
					continue
				_craft.take(i)
				if container != "":
					if _craft.is_empty_slot(i):
						_craft.set_slot(i, Items.id_of(container), 1)
					else:
						_give(Items.id_of(container), 1)
		if not shift:
			return
		result = Crafting.result_of(_craft_grid(), _craft_width)


## Furnace output: take only (the whole stack, or into the inventory).
func _click_output(slot: Dictionary, shift: bool) -> void:
	var content := _content(slot)
	var id: int = content[0]
	var count: int = content[1]
	if count == 0:
		return
	if shift:
		var left := player.inventory.add(id, count)
		Stats.smelted(id, count - left)
		_put(slot, id, left)
	elif _held_count == 0 or (_held_id == id and _held_count + count <= Items.max_stack(id)):
		_held_id = id
		_held_count += count
		_held_damage = 0
		Stats.smelted(id, count)
		_put(slot, Blocks.AIR, 0)


## Shift-click: to the other part of the window.
func _quick_move(slot: Dictionary) -> void:
	var content := _content(slot)
	var id: int = content[0]
	if content[1] == 0:
		return
	var left: int = content[1]
	if slot.kind == Kind.INVENTORY:
		match _mode:
			Mode.CHEST, Mode.LARGE_CHEST, Mode.DISPENSER:
				for inventory in _containers:
					left = _insert(inventory, id, left, content[2], 0, inventory.size())
			Mode.FURNACE:
				if Smelting.result_of(id) != Blocks.AIR:
					left = _insert(_container, id, left, content[2], 0, 1)
				elif Items.fuel_ticks(id) > 0:
					left = _insert(_container, id, left, content[2], 1, 2)
			_ when _armor_slot_for(id) >= 0:
				left = _insert(player.armor, id, left, content[2], _armor_slot_for(id), _armor_slot_for(id) + 1)
				if left > 0:
					left = _quick_move_hotbar(slot, id, left, content[2])
			_:
				left = _quick_move_hotbar(slot, id, left, content[2])
	else:
		# Chest, furnace, crafting grid or armor -> the inventory.
		left = _insert(player.inventory, id, left, content[2], 0, Inventory.SIZE)
	_put(slot, id, left, content[2])


## Shift-click in the inventory: hotbar <-> main inventory.
func _quick_move_hotbar(slot: Dictionary, id: int, left: int, damage: int) -> int:
	var in_hotbar: bool = slot.index < Inventory.HOTBAR_SIZE
	var from := Inventory.HOTBAR_SIZE if in_hotbar else 0
	var to := Inventory.SIZE if in_hotbar else Inventory.HOTBAR_SIZE
	return _insert(player.inventory, id, left, damage, from, to)


## The armor slot an item is worn in, -1 if it isn't armor (survival
## inventory only, where the armor slots are).
func _armor_slot_for(id: int) -> int:
	if _mode != Mode.INVENTORY or _creative:
		return -1
	var slot := Items.armor_slot_of(id)
	if slot < 0 or not player.armor.is_empty_slot(slot):
		return -1
	return slot


func _fits_armor(id: int, slot: int) -> bool:
	return Items.armor_slot_of(id) == slot


## Puts items into slots [from, to) of an inventory: existing stacks first,
## then empty slots. Returns what did not fit.
func _insert(inventory: Inventory, id: int, count: int, damage: int, from: int, to: int) -> int:
	var stack := Items.max_stack(id)
	for pass_empty in [false, true]:
		for i in range(from, to):
			if count == 0:
				return 0
			if i == inventory.locked:
				continue
			var empty := inventory.is_empty_slot(i)
			if empty != pass_empty or (not empty and (inventory.id_at(i) != id or inventory.damage_at(i) != damage)):
				continue
			var moved := mini(count, stack - inventory.count_at(i))
			if moved > 0:
				inventory.set_slot(i, id, inventory.count_at(i) + moved, damage)
				count -= moved
	return count


## Number key over a slot: exchange it with hotbar slot `hotbar`.
func _swap_with_hotbar(slot: Dictionary, hotbar: int) -> void:
	var inventory := player.inventory
	if hotbar == inventory.locked or _locked(slot):
		return
	match slot.kind:
		Kind.INVENTORY:
			if slot.index != hotbar:
				inventory.swap(slot.index, hotbar)
		Kind.CATALOG:
			var id: int = _content(slot)[0]
			if id != Blocks.AIR:
				inventory.set_slot(hotbar, id, Items.max_stack(id))
		Kind.CRAFT, Kind.CONTAINER, Kind.OUTPUT:
			var content := _content(slot)
			if slot.kind == Kind.OUTPUT and not inventory.is_empty_slot(hotbar):
				return
			_put(slot, inventory.id_at(hotbar), inventory.count_at(hotbar), inventory.damage_at(hotbar))
			inventory.set_slot(hotbar, content[0], content[1], content[2])
	_refresh()


## Q over a slot: throw one item (or the stack) out of it.
func _throw_from_slot(slot: Dictionary, whole: bool) -> void:
	if _inventory_of(slot) == null:
		return
	var content := _content(slot)
	if content[1] == 0:
		return
	var thrown: int = content[1] if whole else 1
	player.throw_items(content[0], thrown, content[2])
	_put(slot, content[0], content[1] - thrown, content[2])
