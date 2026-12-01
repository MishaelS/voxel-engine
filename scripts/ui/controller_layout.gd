class_name ControllerLayout
extends Control
## A picture of the controller (the Controls screen): its body
## (gui/controller/layout.png, lightened to grey) with the sticks, the D-pad
## and the buttons of the kind in use (GamepadGlyphs' picture set) on it,
## close together, their pixels two thirds of the body's. A connected controller
## shows what is pressed: buttons go down, the sticks lean. Around it, what
## each does, a line from the button to its name (like the modern game's
## controller picture).

const P := UiTheme.PIXEL
## Screen pixels for one of the body's pixels, and one of the buttons'.
const BODY_SCALE := float(P)
const PART_SCALE := 2.0 * P / 3.0
## The picture's size and the body's place in it (body pixels).
const WIDTH := 232
const HEIGHT := 168
const BODY := Vector2(-8, 10)

## [picture rect, pressed picture rect, center (body pixels), button].
const PARTS := [
	[Rect2(139, 0, 17, 15), Rect2(139, 15, 17, 15), Vector2(44, 13), "lt"],
	[Rect2(122, 0, 17, 15), Rect2(122, 15, 17, 15), Vector2(188, 13), "rt"],
	[Rect2(97, 0, 25, 13), Rect2(97, 13, 25, 13), Vector2(58, 22), JOY_BUTTON_LEFT_SHOULDER],
	[Rect2(72, 0, 25, 13), Rect2(72, 13, 25, 13), Vector2(174, 22), JOY_BUTTON_RIGHT_SHOULDER],
	[Rect2(87, 26, 15, 15), Rect2(87, 41, 15, 15), Vector2(105, 64), JOY_BUTTON_BACK],
	[Rect2(72, 26, 15, 15), Rect2(72, 41, 15, 15), Vector2(127, 64), JOY_BUTTON_START],
	[Rect2(54, 0, 18, 18), Rect2(54, 18, 18, 18), Vector2(176, 50), JOY_BUTTON_Y],
	[Rect2(36, 0, 18, 18), Rect2(36, 18, 18, 18), Vector2(163, 62), JOY_BUTTON_X],
	[Rect2(18, 0, 18, 18), Rect2(18, 18, 18, 18), Vector2(189, 62), JOY_BUTTON_B],
	[Rect2(0, 0, 18, 18), Rect2(0, 18, 18, 18), Vector2(176, 74), JOY_BUTTON_A],
	[Rect2(0, 72, 46, 46), Rect2(0, 72, 46, 46), Vector2(92, 98), "dpad"],
]
## The sticks: [center (body pixels), Godot's x and y axes, its button].
const STICKS := [
	[Vector2(58, 62), JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_BUTTON_LEFT_STICK],
	[Vector2(140, 98), JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_BUTTON_RIGHT_STICK],
]
const STICK := Rect2(184, 72, 46, 46)
const STICK_PRESSED := Rect2(138, 72, 46, 46)

## The names round it: [the button's place (body pixels), side, text].
const CALLOUTS := [
	[Vector2(44, 13), -1, "Place / Use"], [Vector2(58, 22), -1, "Hotbar"],
	[Vector2(105, 64), -1, "Player List"], [Vector2(58, 62), -1, "Walk / Faster"],
	[Vector2(92, 87), -1, "Camera"], [Vector2(81, 98), -1, "Screenshot"],
	[Vector2(103, 98), -1, "Chat"], [Vector2(92, 109), -1, "Drop"],
	[Vector2(188, 13), 1, "Break / Attack"], [Vector2(174, 22), 1, "Hotbar"],
	[Vector2(127, 64), 1, "Game Menu"], [Vector2(176, 50), 1, "Inventory"],
	[Vector2(189, 62), 1, "Sneak"], [Vector2(163, 62), 1, "Pick Block"],
	[Vector2(176, 74), 1, "Jump"], [Vector2(140, 98), 1, "Look Around"],
]
const LINE := Color8(150, 214, 120)
## Least room between two names (screen pixels).
const NAME_GAP := 15 * P

var _body: TextureRect


func _init() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT) * BODY_SCALE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ready() -> void:
	Gamepad.changed.connect(queue_redraw)
	# The body: a picture under the drawing (the part of layout.png with it).
	var region := AtlasTexture.new()
	region.atlas = TexturePacks.load_texture(GamepadGlyphs.DIR + "layout.png")
	region.region = Rect2(0, 0, 256, 168)
	_body = TextureRect.new()
	_body.texture = region
	_body.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_body.stretch_mode = TextureRect.STRETCH_SCALE
	_body.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_body.show_behind_parent = true
	_body.self_modulate = Color(2.6, 2.6, 2.7) # (grey, lighter than the menus behind it)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.size = Vector2(256, 168) * BODY_SCALE
	add_child(_body)
	resized.connect(_place_body)
	_place_body()


## Where the picture starts (screen pixels): centered.
func _origin() -> Vector2:
	return (Vector2(floorf((size.x / BODY_SCALE - WIDTH) / 2.0), 0) * BODY_SCALE).round()


func _place_body() -> void:
	_body.position = _origin() + BODY * BODY_SCALE


func _process(_delta: float) -> void:
	if Gamepad.connected():
		queue_redraw() # (what is pressed)


## A part of the picture set centered at `center` (body pixels).
func _part(atlas: Texture2D, source: Rect2, center: Vector2) -> void:
	var drawn := source.size * PART_SCALE
	var at := (_origin() + (BODY + center) * BODY_SCALE - drawn / 2.0).round()
	draw_texture_rect_region(atlas, Rect2(at, drawn), source)


func _draw() -> void:
	var atlas := GamepadGlyphs.atlas()
	var pad := Gamepad.device
	var live := Gamepad.connected()
	for part: Array in PARTS:
		var key: Variant = part[3]
		var down := false
		if live:
			if key is int:
				down = Input.is_joy_button_pressed(pad, key)
			elif key == "lt":
				down = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) > 0.5
			elif key == "rt":
				down = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.5
		_part(atlas, part[1] if down else part[0], part[2])
	for stick: Array in STICKS:
		var lean := Vector2.ZERO
		var pressed := false
		if live:
			lean = Vector2(Input.get_joy_axis(pad, stick[1]), Input.get_joy_axis(pad, stick[2])) * 3.0
			pressed = Input.is_joy_button_pressed(pad, stick[3])
		_part(atlas, STICK_PRESSED if pressed else STICK, stick[0] + lean.round())
	_draw_callouts()


## The names on both sides, each with its line: from the button up or down
## to the name's height, then out to it.
func _draw_callouts() -> void:
	var font := UiTheme.font()
	var font_size := UiTheme.FONT_SIZE
	var body_left := _origin().x + BODY.x * BODY_SCALE + 8 * BODY_SCALE
	var body_right := body_left + 216 * BODY_SCALE
	for side in [-1, 1]:
		var mine: Array = CALLOUTS.filter(func(c: Array) -> bool: return c[1] == side)
		mine.sort_custom(func(a: Array, b: Array) -> bool: return a[0].y < b[0].y)
		var last := -INF
		for callout: Array in mine:
			var at: Vector2 = (_origin() + (BODY + callout[0]) * BODY_SCALE).round()
			var y := maxf(at.y, last + NAME_GAP)
			last = y
			var edge := body_left - 4 * P if side < 0 else body_right + 4 * P
			var thin := float(P) / 2.0
			draw_line(at, Vector2(at.x, y), LINE, thin)
			draw_line(Vector2(at.x, y), Vector2(edge, y), LINE, thin)
			draw_rect(Rect2(at - Vector2(P, P), Vector2(2 * P, 2 * P)), LINE)
			var text := Lang.t(callout[2])
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var x := edge - 2 * P - width if side < 0 else edge + 2 * P
			var baseline := y + font_size * 0.35
			draw_string(font, Vector2(x + P, baseline + P), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, UiTheme.SHADOW_COLOR)
			draw_string(font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
