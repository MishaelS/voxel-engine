class_name TitleSlideshow
extends Node3D
## Background of the title screen: pictures of the game's worlds one after
## another, each shown for SLIDE_SECONDS while it slowly comes closer and
## drifts aside (a few percent), then fading into the next over
## FADE_SECONDS. The order is shuffled, no picture twice in a row; behind
## the menu's blur like the panorama was.
##
## The pictures: a texture pack's title/backgrounds/ (png or jpg), else the
## game's own, assets/textures/title/backgrounds/. A pack's still picture
## (title/background.png) alone also works (shown still).

const FOLDER := "res://assets/textures/title/backgrounds/"
const PACK_FOLDER := "title/backgrounds/"
const SLIDE_SECONDS := 9.0
const FADE_SECONDS := 2.5
## How much nearer a picture comes over its time, and how far it drifts
## (shares of the screen).
const ZOOM := 0.07
const DRIFT := 0.025

var camera: Camera3D

var _pictures: Array[Texture2D] = []
var _order: Array[int] = []
var _shown: Array[TextureRect] = [] # [the one fading out, the one coming in]
var _time := 0.0
var _current := -1
var _moves := {} # TextureRect -> Vector2 (its drift's way)
var _box: Control
## Zooms and drifts the picture in its texture coordinates, smoothly (a
## Control moved and resized each frame snaps to whole pixels and, with the
## GUI's pixel-sharp sampling, crept in steps: the pictures twitched).
const SHADER := """
shader_type canvas_item;
uniform vec2 cover = vec2(1.0); // share of the picture across / down the screen
uniform float zoom = 1.0;
uniform vec2 drift = vec2(0.0);
void fragment() {
	vec2 uv = (UV - 0.5) * cover / zoom + 0.5 + drift;
	COLOR = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0))) * vec4(1.0, 1.0, 1.0, COLOR.a);
}
"""
static var _shader: Shader


func _ready() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	camera = Camera3D.new()
	camera.current = true
	add_child(camera)
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	_box = Control.new()
	_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box.clip_contents = true
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_box)
	_pictures = pictures()
	if _pictures.is_empty():
		set_process(false)
		return
	_next()
	_shown[-1].modulate.a = 1.0


## The pictures to show: a texture pack's, else the game's.
static func pictures() -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	for name in TexturePacks.list_files(PACK_FOLDER):
		if name.get_extension().to_lower() in ["png", "jpg", "jpeg"]:
			var image := Image.new()
			var bytes := TexturePacks.read_file(PACK_FOLDER + name)
			var ok := image.load_png_from_buffer(bytes) if name.get_extension().to_lower() == "png" else image.load_jpg_from_buffer(bytes)
			if ok == OK:
				result.append(ImageTexture.create_from_image(image))
	if result.is_empty():
		var still := TexturePacks.read_file("title/background.png")
		var image := Image.new()
		if not still.is_empty() and image.load_png_from_buffer(still) == OK:
			result.append(ImageTexture.create_from_image(image))
	if result.is_empty():
		for file in ResourceLoader.list_directory(FOLDER):
			if file.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp"]:
				var texture := load(FOLDER + file) as Texture2D
				if texture:
					result.append(texture)
	return result


## The next picture comes in over the one shown.
func _next() -> void:
	if _order.is_empty():
		for i in _pictures.size():
			_order.append(i)
		_order.shuffle()
		if _pictures.size() > 1 and _order[0] == _current:
			_order.append(_order.pop_front()) # (not the same one twice in a row)
	_current = _order.pop_front()
	var rect := TextureRect.new()
	rect.texture = _pictures[_current]
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate.a = 0.0
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = _shader
	rect.material = material
	_box.add_child(rect)
	_moves[rect] = Vector2.from_angle(randf() * TAU)
	_shown.append(rect)
	while _shown.size() > 2:
		var old: TextureRect = _shown.pop_front()
		_moves.erase(old)
		old.queue_free()
	_time = 0.0


func _process(delta: float) -> void:
	_time += delta
	if _pictures.size() > 1 and _time >= SLIDE_SECONDS:
		_next()
	var fade := clampf(_time / FADE_SECONDS, 0.0, 1.0)
	fade = fade * fade * (3.0 - 2.0 * fade)
	var screen := _box.size
	for rect in _shown:
		var incoming := rect == _shown[-1]
		if incoming:
			rect.modulate.a = fade
		# Its own time: from when it came in to when the next is over it.
		var age: float = rect.get_meta("age", 0.0) + delta
		rect.set_meta("age", age)
		var t := clampf(age / (SLIDE_SECONDS + FADE_SECONDS), 0.0, 1.0)
		var material := rect.material as ShaderMaterial
		# Covering the screen like KEEP_ASPECT_COVERED: the part of the picture
		# of the screen's shape.
		var picture := rect.texture.get_size()
		var cover := Vector2.ONE
		if screen.y > 0.0 and picture.y > 0.0:
			var screen_aspect := screen.x / screen.y
			var picture_aspect := picture.x / picture.y
			if screen_aspect > picture_aspect:
				cover.y = picture_aspect / screen_aspect
			else:
				cover.x = screen_aspect / picture_aspect
		var zoom := 1.0 + ZOOM * t
		material.set_shader_parameter("cover", cover)
		material.set_shader_parameter("zoom", zoom)
		# The drift grows with the zoom from nothing, so it always stays inside
		# the edge the zoom leaves (DRIFT is under ZOOM / 2): an even glide.
		var drift: Vector2 = _moves.get(rect, Vector2.ZERO) * DRIFT * t
		material.set_shader_parameter("drift", drift)
