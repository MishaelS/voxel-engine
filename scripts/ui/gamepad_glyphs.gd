class_name GamepadGlyphs
extends RefCounted
## The controller's button pictures (gui/controller/<kind>.png: one picture
## set a controller kind - Xbox One, Xbox 360, PS3/4/5, Switch, Steam,
## Steam Deck - all laid out alike, a texture pack may have its own) and
## what the buttons do (Gamepad), for the Controls screen.

const DIR := "res://assets/textures/gui/controller/"

## The small 15 x 15 pictures (by Godot's button, or "lt", "rt", the sticks).
## Buttons go by their place (A: the bottom one, B the right, X the left, Y
## the top), so a PlayStation's cross or a Switch's B is the same one.
const SMALL := {
	JOY_BUTTON_A: Vector2i(0, 118), JOY_BUTTON_B: Vector2i(15, 118),
	JOY_BUTTON_X: Vector2i(30, 118), JOY_BUTTON_Y: Vector2i(45, 118),
	JOY_BUTTON_DPAD_UP: Vector2i(60, 118), JOY_BUTTON_DPAD_RIGHT: Vector2i(75, 118),
	JOY_BUTTON_DPAD_DOWN: Vector2i(90, 118), JOY_BUTTON_DPAD_LEFT: Vector2i(105, 118),
	JOY_BUTTON_LEFT_SHOULDER: Vector2i(0, 133), JOY_BUTTON_RIGHT_SHOULDER: Vector2i(15, 133),
	"lt": Vector2i(30, 133), "rt": Vector2i(45, 133),
	JOY_BUTTON_LEFT_STICK: Vector2i(60, 133), JOY_BUTTON_RIGHT_STICK: Vector2i(75, 133),
	JOY_BUTTON_START: Vector2i(90, 133), JOY_BUTTON_BACK: Vector2i(105, 133),
	"left_stick": Vector2i(0, 148), "right_stick": Vector2i(60, 148),
}
const SMALL_SIZE := 15

## What the controls do: [[pictures...], label] in the world, then in the
## menus and windows (as Gamepad does them).
const IN_WORLD := [
	[["left_stick"], "Walk"],
	[[JOY_BUTTON_LEFT_STICK], "Fly Faster (Creative)"],
	[["right_stick"], "Look Around"],
	[["rt"], "Break / Attack"],
	[["lt"], "Place / Use"],
	[[JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER], "Hotbar"],
	[[JOY_BUTTON_A], "Jump / Fly"],
	[[JOY_BUTTON_B], "Sneak"],
	[[JOY_BUTTON_Y], "Open Inventory"],
	[[JOY_BUTTON_X], "Pick Block"],
	[[JOY_BUTTON_START], "Game Menu"],
	[[JOY_BUTTON_BACK], "Player List"],
	[[JOY_BUTTON_DPAD_DOWN], "Drop Selected Item"],
	[[JOY_BUTTON_DPAD_RIGHT], "Open Chat"],
	[[JOY_BUTTON_DPAD_UP], "Toggle Perspective"],
	[[JOY_BUTTON_DPAD_LEFT], "Take Screenshot"],
]
const IN_MENUS := [
	[["left_stick"], "Move the Cursor"],
	[[JOY_BUTTON_A], "Click"],
	[[JOY_BUTTON_X], "Right Click"],
	[[JOY_BUTTON_Y], "Move a Stack Across"],
	[["right_stick"], "Scroll"],
	[[JOY_BUTTON_B], "Back"],
]

static var _atlases := {}


## The picture set of a controller kind (the one in use by default).
static func atlas(kind: String = "") -> Texture2D:
	if kind == "":
		kind = Gamepad.kind
	if not _atlases.has(kind):
		var path := DIR + kind + ".png"
		if not ResourceLoader.exists(path):
			path = DIR + "xbox_one.png"
		_atlases[kind] = TexturePacks.load_texture(path)
	return _atlases[kind]


## A small picture of a button (`key`: a JOY_BUTTON_*, "lt", "rt",
## "left_stick", "right_stick").
static func icon(key: Variant, kind: String = "") -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = atlas(kind)
	texture.region = Rect2(SMALL.get(key, Vector2i(0, 118)), Vector2(SMALL_SIZE, SMALL_SIZE))
	return texture


## The kind's name for people.
static func kind_name(kind: String = "") -> String:
	if kind == "":
		kind = Gamepad.kind
	return {"xbox_one": "Xbox", "xbox_360": "Xbox 360", "ps3": "PlayStation 3", "ps4": "PlayStation 4",
		"ps5": "PlayStation 5", "switch": "Nintendo Switch", "steam": "Steam Controller",
		"steam_deck": "Steam Deck"}.get(kind, "Xbox")
