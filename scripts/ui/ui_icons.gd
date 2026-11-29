class_name UiIcons
extends RefCounted
## Small pictures for square menu buttons, drawn here pixel by pixel ('#'
## a pixel) and scaled like the rest of the GUI: shuffle (a random name or
## seed), a folder, a globe (the language), a question mark (help).

const SHUFFLE: Array[String] = [
	"...........",
	".......##..",
	"###...####.",
	"...#.#.##..",
	"....#......",
	"...#.#.##..",
	"###...####.",
	".......##..",
	"...........",
]
const FOLDER: Array[String] = [
	"...........",
	".####......",
	"#....#####.",
	"#.........#",
	"#.........#",
	"#.........#",
	"#.........#",
	"###########",
	"...........",
]
const GLOBE: Array[String] = [
	"...#####...",
	"..#..#..#..",
	".#..#.#..#.",
	".#########.",
	".#..#.#..#.",
	".#########.",
	".#..#.#..#.",
	"..#..#..#..",
	"...#####...",
]
const HELP: Array[String] = [
	"...#####...",
	"..##...##..",
	".......##..",
	"......##...",
	".....##....",
	".....##....",
	"...........",
	".....##....",
	".....##....",
]

static var _made := {}


## The picture of `rows`, white (a button tints it), UiTheme.PIXEL to a pixel.
static func make(rows: Array[String]) -> ImageTexture:
	var key := "".join(rows)
	if not _made.has(key):
		var scale := UiTheme.PIXEL
		var image := Image.create(rows[0].length() * scale, rows.size() * scale, false, Image.FORMAT_RGBA8)
		for y in rows.size():
			for x in rows[y].length():
				if rows[y][x] == "#":
					image.fill_rect(Rect2i(x * scale, y * scale, scale, scale), Color.WHITE)
		_made[key] = ImageTexture.create_from_image(image)
	return _made[key]


## A square button with one of the pictures.
static func button(rows: Array[String], tooltip: String, on_pressed: Callable) -> Button:
	var result := Button.new()
	result.icon = make(rows)
	result.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.focus_mode = Control.FOCUS_NONE
	result.tooltip_text = tooltip
	result.custom_minimum_size = Vector2(UiTheme.BUTTON_HEIGHT, UiTheme.BUTTON_HEIGHT)
	result.add_theme_color_override("icon_normal_color", UiTheme.TEXT_COLOR)
	result.add_theme_color_override("icon_hover_color", UiTheme.HOVER_TEXT_COLOR)
	result.add_theme_color_override("icon_pressed_color", UiTheme.HOVER_TEXT_COLOR)
	result.pressed.connect(on_pressed)
	return result
