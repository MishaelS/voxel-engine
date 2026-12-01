extends Node
## Autoload "Gamepad": controllers. The game is played with a controller
## the way it is with the keys and the mouse: the sticks and the buttons are
## turned into the same input (actions, mouse buttons, the mouse's moves),
## so everything that works with the keys and the mouse works with them.
##
## Whichever was used last is the one in use (`active`): a controller's
## button or stick switches to it, a key, a mouse click or a real move of
## the mouse back to the keys and the mouse. Which controller it is (`kind`:
## Xbox, PlayStation, Switch, Steam...) picks the button pictures
## (GamepadGlyphs).
##
## In the world (the mouse captured), like the modern game's controller
## layout: the left stick walks (as far as it is pushed; pressed in: faster),
## the right one looks round (the Look Speed setting; Invert Mouse too); RT
## breaks / hits, LT places / uses, LB / RB go through the hotbar; A jumps,
## B sneaks, Y opens the inventory, X picks the block; Start opens the game
## menu, Back (held) shows the players; the D-pad: down drops the item, right
## opens the chat, up turns the camera (third person), left takes a
## screenshot.
## In the menus and windows: a cursor (controller/cursor.png) moved by the
## left stick (the D-pad nudges it a pixel), A clicks, X right-clicks, Y
## shift-clicks (moves a stack across in the inventory), the right stick
## scrolls, B and Start go back.

signal changed

## The stick dead zone (Godot's axes, -1..1).
const DEADZONE := 0.2
## Looking round with the right stick fully over: degrees a second (at 100%).
const LOOK_DEGREES := 240.0
## The menu cursor with the left stick fully over: screen heights a second.
const CURSOR_SPEED := 1.1
## Right stick scrolling in the menus: steps a second fully over.
const SCROLL_RATE := 12.0
## The mouse moved this far (window pixels, within a moment): back to it.
const MOUSE_TRAVEL := 40.0
var _mouse_travel := 0.0
var _mouse_last := 0
## Events made here (they don't switch the device back).
const OWN_DEVICE := 77

## The last input came from a controller.
var active := false
## The controller last used (Godot device id) and its kind (a picture set in
## gui/controller/: xbox_one, xbox_360, ps3, ps4, ps5, switch, steam, steam_deck).
var device := 0
var kind := "xbox_one"

## In the world: button -> action (pressed and released with it).
const WORLD_ACTIONS := {
	JOY_BUTTON_A: "jump",
	JOY_BUTTON_B: "sneak",
	JOY_BUTTON_Y: "inventory",
	JOY_BUTTON_LEFT_STICK: "sprint",
	JOY_BUTTON_START: "ui_cancel",
	JOY_BUTTON_DPAD_DOWN: "drop_item",
	JOY_BUTTON_DPAD_UP: "toggle_perspective",
	JOY_BUTTON_DPAD_RIGHT: "open_chat",
	JOY_BUTTON_DPAD_LEFT: "screenshot",
}
## In the world: button -> mouse button it stands for.
const WORLD_MOUSE := {
	JOY_BUTTON_X: MOUSE_BUTTON_MIDDLE,
	JOY_BUTTON_LEFT_SHOULDER: MOUSE_BUTTON_WHEEL_UP,
	JOY_BUTTON_RIGHT_SHOULDER: MOUSE_BUTTON_WHEEL_DOWN,
}
## Back held: the player list shows (PlayerList), like Tab.
var list_held := false

var _moving := {} # move action -> strength pressed
var _triggers := [false, false] # LT, RT held (as the right / left mouse button)
var _buttons_down := {} # mouse button -> held in the menus
var _cursor_layer: CanvasLayer
var _cursor: TextureRect
var _cursor_at := Vector2(-1, -1)
var _scroll := 0.0
## The hints along the bottom (which buttons do what here), and for what.
var _hints: HBoxContainer
var _hints_for := ""

## The hints: [[picture, text]...] in a window (the inventory) and the menus.
const INVENTORY_HINTS := [[JOY_BUTTON_A, "Take"], [JOY_BUTTON_X, "Take Half"], [JOY_BUTTON_Y, "Quick Move"],
	[JOY_BUTTON_B, "Exit"]]
const MENU_HINTS := [["left_stick", "Move the Cursor"], [JOY_BUTTON_A, "Select"], [JOY_BUTTON_B, "Back"]]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The controller's buttons are this node's alone: Godot's own ui_*
	# actions would also take them (B going back on top of sneaking...).
	for action in InputMap.get_actions():
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				InputMap.action_erase_event(action, event)
	_cursor_layer = CanvasLayer.new()
	_cursor_layer.layer = 128
	add_child(_cursor_layer)
	_cursor = TextureRect.new()
	_cursor.texture = load("res://assets/textures/gui/controller/cursor.png")
	_cursor.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_cursor.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cursor.size = Vector2(16, 16) * UiTheme.PIXEL
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.visible = false
	_cursor_layer.add_child(_cursor)
	_hints = HBoxContainer.new()
	_hints.add_theme_constant_override("separation", 10 * UiTheme.PIXEL)
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints.visible = false
	_cursor_layer.add_child(_hints)
	Input.joy_connection_changed.connect(func(id: int, connected: bool) -> void:
		if connected and not active:
			_set_kind(id)
		elif not connected and id == device and active:
			_set_active(false, device))
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		_set_kind(pads[0])


## Whether a controller is connected at all.
func connected() -> bool:
	return not Input.get_connected_joypads().is_empty()


# --- Which device -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event.device == OWN_DEVICE:
		return
	if event is InputEventJoypadButton:
		_set_active(true, event.device)
		_button(event.button_index, event.pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.5:
			_set_active(true, event.device)
		get_viewport().set_input_as_handled()
	elif active and ((event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed)):
		_set_active(false, device)
	elif active and event is InputEventMouseMotion:
		# A real move of the mouse, not a twitch of the desk (or the jump
		# the mouse makes when it is captured): MOUSE_TRAVEL pixels soon.
		var now := Time.get_ticks_msec()
		if now - _mouse_last > 250:
			_mouse_travel = 0.0
		_mouse_last = now
		_mouse_travel += (event as InputEventMouseMotion).relative.length()
		if _mouse_travel > MOUSE_TRAVEL:
			_set_active(false, device)


func _set_active(on: bool, id: int) -> void:
	var was_kind := kind
	if on:
		_set_kind(id)
	if on == active and kind == was_kind:
		return
	active = on
	if not on:
		_release_all()
		_cursor.visible = false
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			if _cursor_at.x >= 0.0:
				Input.warp_mouse(_cursor_at * get_tree().root.content_scale_factor)
	else:
		_cursor_at = get_viewport().get_mouse_position()
	changed.emit()


func _set_kind(id: int) -> void:
	device = id
	var name := Input.get_joy_name(id).to_lower()
	if "deck" in name:
		kind = "steam_deck"
	elif "steam" in name:
		kind = "steam"
	elif "dualsense" in name or "ps5" in name:
		kind = "ps5"
	elif "ps3" in name or "dualshock 3" in name or "playstation 3" in name:
		kind = "ps3"
	elif "dualshock" in name or "ps4" in name or "playstation" in name or "sony" in name:
		kind = "ps4"
	elif "switch" in name or "nintendo" in name or "joy-con" in name or "pro controller" in name:
		kind = "switch"
	elif "360" in name:
		kind = "xbox_360"
	else:
		kind = "xbox_one"


# --- Playing ------------------------------------------------------------------------

func _playing() -> bool:
	return GameInput.is_captured() and not GameInput.is_blocked() and not GameInput.touch


func _button(index: int, pressed: bool) -> void:
	if GameInput.touch:
		return
	if _playing() or (not pressed and _held_in_world(index)):
		if pressed:
			_world_held[index] = true
		else:
			_world_held.erase(index)
		if index == JOY_BUTTON_BACK:
			list_held = pressed
		elif WORLD_ACTIONS.has(index):
			_action(WORLD_ACTIONS[index], pressed)
		elif WORLD_MOUSE.has(index):
			var mouse: int = WORLD_MOUSE[index]
			if mouse in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				if pressed:
					_mouse(mouse, true)
					_mouse(mouse, false)
			else:
				_mouse(mouse, pressed)
		return
	# The menus.
	match index:
		JOY_BUTTON_A:
			_menu_click(MOUSE_BUTTON_LEFT, pressed, false)
		JOY_BUTTON_X:
			_menu_click(MOUSE_BUTTON_RIGHT, pressed, false)
		JOY_BUTTON_Y:
			_menu_click(MOUSE_BUTTON_LEFT, pressed, true)
		JOY_BUTTON_B, JOY_BUTTON_START:
			if pressed:
				_action("ui_cancel", true)
				_action("ui_cancel", false)
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			if pressed:
				var step: Vector2 = {JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN,
					JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT}[index]
				_move_cursor(step * UiTheme.PIXEL)


## A world button let go after a window opened over it (the inventory on Y):
## still released as it was pressed.
var _world_held := {}
func _held_in_world(index: int) -> bool:
	return _world_held.has(index)


func _action(action: String, pressed: bool, strength: float = 1.0) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = strength if pressed else 0.0
	event.device = OWN_DEVICE
	Input.parse_input_event(event)


func _mouse(index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.device = OWN_DEVICE
	var at := get_viewport().get_visible_rect().size / 2.0
	event.position = at
	event.global_position = at
	Input.parse_input_event(event)


func _process(delta: float) -> void:
	if not active or GameInput.touch:
		if _cursor.visible:
			_cursor.visible = false
		_show_hints("")
		return
	_show_hints("" if _playing() else ("inventory" if InventoryScreen.showing else "menu"))
	var pad := device
	var left := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
	var right := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
	left = _shaped(left)
	right = _shaped(right)
	var playing := _playing()
	_walk(left if playing else Vector2.ZERO)
	_trigger(0, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) if playing else 0.0, MOUSE_BUTTON_RIGHT)
	_trigger(1, Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) if playing else 0.0, MOUSE_BUTTON_LEFT)
	if playing:
		_cursor.visible = false
		if right != Vector2.ZERO:
			var sensitivity: float = Player.MOUSE_SENSITIVITY * Settings.get_value("mouse_sensitivity") / 100.0
			var speed: float = deg_to_rad(LOOK_DEGREES) * Settings.get_value("controller_look_speed") / 100.0
			var motion := InputEventMouseMotion.new()
			motion.device = OWN_DEVICE
			motion.relative = right * Vector2(1.0, 0.7) * speed * delta / sensitivity
			Input.parse_input_event(motion)
		return
	# A window or a menu: the cursor.
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_cursor.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	if left != Vector2.ZERO:
		var screen := get_viewport().get_visible_rect().size
		_move_cursor(left * screen.y * CURSOR_SPEED * delta)
	elif _cursor_at.x < 0.0:
		_move_cursor(Vector2.ZERO)
	if absf(right.y) > 0.0:
		_scroll += right.y * SCROLL_RATE * delta
		while absf(_scroll) >= 1.0:
			var down := _scroll > 0.0
			_scroll -= 1.0 if down else -1.0
			_menu_click(MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP, true, false)
			_menu_click(MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP, false, false)
	else:
		_scroll = 0.0


## A stick past the dead zone, rescaled from it, its tilt squared (fine aim
## near the middle).
func _shaped(stick: Vector2) -> Vector2:
	var length := stick.length()
	if length < DEADZONE:
		return Vector2.ZERO
	var t := minf((length - DEADZONE) / (1.0 - DEADZONE), 1.0)
	return stick / length * t * t


func _walk(stick: Vector2) -> void:
	var wanted := {"move_forward": maxf(-stick.y, 0.0), "move_back": maxf(stick.y, 0.0),
		"move_left": maxf(-stick.x, 0.0), "move_right": maxf(stick.x, 0.0)}
	for action: String in wanted:
		var strength: float = wanted[action]
		# Walking goes by the stick's tilt, not its square.
		strength = sqrt(strength) if strength > 0.0 else 0.0
		if strength > 0.0:
			Input.action_press(action, strength)
			_moving[action] = strength
		elif _moving.has(action):
			Input.action_release(action)
			_moving.erase(action)


func _trigger(which: int, value: float, mouse: int) -> void:
	var held: bool = _triggers[which]
	if not held and value > 0.5:
		_triggers[which] = true
		_mouse(mouse, true)
	elif held and value < 0.3:
		_triggers[which] = false
		_mouse(mouse, false)


func _release_all() -> void:
	list_held = false
	_walk(Vector2.ZERO)
	_trigger(0, 0.0, MOUSE_BUTTON_RIGHT)
	_trigger(1, 0.0, MOUSE_BUTTON_LEFT)
	for button: int in _buttons_down.keys():
		_menu_click(button, false, false)


# --- The menu cursor ----------------------------------------------------------------

func _move_cursor(by: Vector2) -> void:
	var screen := get_viewport().get_visible_rect().size
	if _cursor_at.x < 0.0:
		_cursor_at = screen / 2.0
	_cursor_at = (_cursor_at + by).clamp(Vector2.ZERO, screen - Vector2.ONE)
	_cursor.position = _cursor_at - _cursor.size / 2.0
	var motion := InputEventMouseMotion.new()
	motion.device = OWN_DEVICE
	motion.position = _cursor_at
	motion.global_position = _cursor_at
	motion.relative = by
	motion.button_mask = _mask()
	get_viewport().push_input(motion, true)


func _menu_click(index: int, pressed: bool, shift: bool) -> void:
	if _cursor_at.x < 0.0:
		_move_cursor(Vector2.ZERO)
	if pressed:
		_buttons_down[index] = true
	else:
		if not _buttons_down.has(index) and index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return
		_buttons_down.erase(index)
	var event := InputEventMouseButton.new()
	event.device = OWN_DEVICE
	event.button_index = index
	event.pressed = pressed
	event.shift_pressed = shift
	event.position = _cursor_at
	event.global_position = _cursor_at
	event.button_mask = _mask()
	get_viewport().push_input(event, true)


func _mask() -> int:
	var mask := 0
	for button: int in _buttons_down:
		if button <= 3:
			mask |= 1 << (button - 1)
	return mask


# --- Hints --------------------------------------------------------------------------

## Sizes of the hints by the Button Hints setting (Off, Small, Medium, Large).
const HINT_SCALES := [0.0, 0.75, 1.0, 1.5]
## How often the free room for the hints is looked for again (msec).
const HINT_PLACE_MS := 150
## The hints' margin from the screen's edges and from the rest (screen pixels).
const HINT_MARGIN := 4.0
## Rows tried for the hints, from the bottom up (screen pixels apart).
const HINT_ROW_STEP := 4.0

var _hints_scale := -1.0
var _hints_placed_at := 0


## The row of button pictures and what they do ("": none), as big as the
## Button Hints setting says, where it covers nothing (_place_hints).
func _show_hints(what: String) -> void:
	var wanted: float = HINT_SCALES[clampi(int(Settings.get_value("controller_hints")), 0, HINT_SCALES.size() - 1)]
	if wanted == 0.0:
		what = ""
	if what != _hints_for:
		_hints_for = what
		_hints_scale = -1.0
		_hints_placed_at = 0
		if what == "":
			_build_hints(0.0)
			return
	if what == "":
		return
	if Time.get_ticks_msec() - _hints_placed_at >= HINT_PLACE_MS:
		_hints_placed_at = Time.get_ticks_msec()
		_place_hints(wanted)


func _build_hints(scale: float) -> void:
	if scale == _hints_scale:
		return
	_hints_scale = scale
	for child in _hints.get_children():
		_hints.remove_child(child)
		child.queue_free()
	if scale == 0.0 or _hints_for == "":
		_hints.visible = false
		return
	var P := UiTheme.PIXEL
	_hints.add_theme_constant_override("separation", roundi(10 * P * scale))
	for hint: Array in (INVENTORY_HINTS if _hints_for == "inventory" else MENU_HINTS):
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", roundi(3 * P * scale))
		pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := TextureRect.new()
		icon.texture = GamepadGlyphs.icon(hint[0])
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = (Vector2(15, 15) * P * scale).round()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_child(icon)
		var label := Label.new()
		label.text = hint[1]
		label.add_theme_font_override("font", UiTheme.font())
		label.add_theme_font_size_override("font_size", roundi(UiTheme.FONT_SIZE * scale))
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_shadow_color", UiTheme.SHADOW_COLOR)
		label.add_theme_constant_override("shadow_offset_x", maxi(roundi(P * scale), 1))
		label.add_theme_constant_override("shadow_offset_y", maxi(roundi(P * scale), 1))
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pair.add_child(label)
		_hints.add_child(pair)
	_hints.reset_size()


## Puts the hints where they cover nothing: as low on the screen as there
## is a row free for them (left first, in a gap between the buttons,
## windows and words), as big as the setting says or smaller (down to Small)
## if that row is too narrow; hidden if nowhere fits.
func _place_hints(wanted: float) -> void:
	var screen := get_viewport().get_visible_rect().size
	var taken := _taken_rects(screen)
	var scales: Array = HINT_SCALES.filter(func(v: float) -> bool: return v > 0.0 and v <= wanted)
	scales.reverse()
	var sizes := {}
	for scale: float in scales:
		sizes[scale] = _hints_size(scale)
	var y := screen.y
	while y > 0.0:
		for scale: float in scales:
			var size: Vector2 = sizes[scale]
			var top := y - size.y - HINT_MARGIN
			if top < HINT_MARGIN:
				continue
			var x := _free_x(taken, Rect2(0, top - HINT_MARGIN, screen.x, size.y + HINT_MARGIN * 2.0), size.x)
			if x >= 0.0:
				_build_hints(scale)
				_hints.position = Vector2(x, top).round()
				_hints.size = size
				_hints.visible = true
				return
		y -= HINT_ROW_STEP
	_hints.visible = false


## How big the hints are at a scale (measured once each).
var _hint_sizes := {}
func _hints_size(scale: float) -> Vector2:
	var key := "%s/%s/%s" % [_hints_for, scale, Settings.get_value("language")]
	if not _hint_sizes.has(key):
		_build_hints(scale)
		_hint_sizes[key] = _hints.get_combined_minimum_size()
	return _hint_sizes[key]


## The leftmost x in `strip` where `width` fits clear of every taken rect
## (-1: nowhere).
func _free_x(taken: Array[Rect2], strip: Rect2, width: float) -> float:
	var blocked: Array = []
	for rect in taken:
		if rect.intersects(strip):
			blocked.append([rect.position.x - HINT_MARGIN, rect.end.x + HINT_MARGIN])
	blocked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var x := HINT_MARGIN * 2.0
	for span: Array in blocked:
		if span[0] - x >= width:
			return x
		x = maxf(x, span[1])
	return x if strip.end.x - HINT_MARGIN * 2.0 - x >= width else -1.0


## What is on the screen now that the hints must not cover: the buttons,
## sliders, words, pictures and windows shown (not the backgrounds filling
## most of the screen, not the world, not the hints themselves).
func _taken_rects(screen: Vector2) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var big := screen.x * screen.y * 0.4
	var walk: Array[Node] = [get_tree().root]
	while not walk.is_empty():
		var node: Node = walk.pop_back()
		for child in node.get_children():
			# (Not the world, its blocks and creatures, nor 3D things; the
			# game's own windows hang under its 3D scene's root, so it is gone
			# through.)
			if child == _cursor_layer or child is VoxelWorld or child is VisualInstance3D or child is Camera3D:
				continue
			if child is CanvasItem and not (child as CanvasItem).visible:
				continue
			if child is CanvasLayer and not (child as CanvasLayer).visible:
				continue
			if child is Control and _counts(child as Control):
				var control := child as Control
				# (Scaled ones, like the inventory window: their drawn size.)
				var rect := control.get_global_transform() * Rect2(Vector2.ZERO, control.size)
				if rect.size.x * rect.size.y < big and rect.size.x > 0.0 and rect.size.y > 0.0 \
						and rect.intersects(Rect2(Vector2.ZERO, screen)):
					rects.append(rect)
			walk.append(child)
	return rects


func _counts(control: Control) -> bool:
	if control is Label:
		return (control as Label).text.strip_edges() != ""
	return control is BaseButton or control is Range or control is LineEdit or control is TextEdit \
		or control is RichTextLabel or control is TextureRect or control is Panel or control is PanelContainer \
		or control is ItemList or control is Hotbar
