class_name DebugGraphs
extends Control
## Graphs in the F3 screen's bottom right, under its short right column
## (F3+2 shows or hides them, kept as the "debug_graphs" setting), like the
## modern game's frame and tick charts; from the top:
## - Memory: the memory used, a line;
## - Chunk jobs: the jobs waiting on the worker threads (generating,
##   lighting, meshing), lines;
## - World: the world's work on the main thread each frame, stacked: loading
##   columns in (stream), taking generated columns, light, meshes, culling;
## - Tick: how long each game tick took, its budget (50 ms, 20 a second) a
##   red line;
## - Frame: how long each frame took, bars green up to 60 fps' 16.7 ms,
##   yellow up to 30 fps' 33.3 ms, red past it, lines at both.
## The newest sample is at the right; the numbers are the latest and the
## highest shown. Chunks and memory are sampled every SLOW_EVERY frames.

const P := UiTheme.PIXEL
const SAMPLES := 220
const SLOW_EVERY := 6
const SLOW_SAMPLES := SAMPLES / SLOW_EVERY
const WIDTH := 110 * P
const HEIGHT := 28 * P
const GAP := 3 * P
const MARGIN := 4 * P

const BACK := Color(0.0, 0.0, 0.0, 0.55)
const GOOD := Color8(80, 220, 90)
const SLOW := Color8(240, 210, 60)
const BAD := Color8(240, 80, 70)
const GUIDE := Color(1, 1, 1, 0.35)
## The world's parts (stacked, in this order) and their colors.
const WORLD_PARTS := ["stream", "generation", "light", "mesh", "cull"]
const WORLD_COLORS := [Color8(110, 160, 255), Color8(120, 220, 120), Color8(255, 220, 90),
	Color8(255, 140, 70), Color8(200, 120, 255)]
const JOB_COLORS := [Color8(120, 220, 120), Color8(255, 220, 90), Color8(255, 140, 70)]

var world: VoxelWorld

var _frame: Array[float] = []
var _tick: Array[float] = []
var _world: Array = [] # [stream, generation, light, mesh, cull] ms a frame
var _jobs: Array = [] # [generating, lighting, meshing]
var _memory: Array[float] = []
var _last_tick := -1
var _frames := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not visible:
		return
	_push(_frame, delta * 1000.0)
	if TickLoop.tick_count != _last_tick:
		_last_tick = TickLoop.tick_count
		_push(_tick, TickLoop.last_tick_ms)
	if world and is_instance_valid(world):
		var times: Dictionary = world.frame_times
		var parts := []
		for part: String in WORLD_PARTS:
			parts.append(float(times.get(part, 0)) / 1000.0)
		_push(_world, parts)
	_frames += 1
	if _frames % SLOW_EVERY == 0:
		if world and is_instance_valid(world):
			_push(_jobs, [float(world.generation_jobs_count()), float(world.light_jobs_count()),
				float(world.mesh_jobs_count())], SLOW_SAMPLES)
		_push(_memory, OS.get_static_memory_usage() / 1048576.0, SLOW_SAMPLES)
	queue_redraw()


func _push(list: Array, value: Variant, most: int = SAMPLES) -> void:
	list.append(value)
	while list.size() > most:
		list.pop_front()


func _draw() -> void:
	var at := Vector2(size.x - MARGIN - WIDTH, size.y - MARGIN - HEIGHT)
	var up := Vector2(0, HEIGHT + GAP)
	_draw_frame(Rect2(at, Vector2(WIDTH, HEIGHT)))
	_draw_tick(Rect2(at - up, Vector2(WIDTH, HEIGHT)))
	_draw_world(Rect2(at - up * 2, Vector2(WIDTH, HEIGHT)))
	_draw_jobs(Rect2(at - up * 3, Vector2(WIDTH, HEIGHT)))
	_draw_memory(Rect2(at - up * 4, Vector2(WIDTH, HEIGHT)))


## The graph's box, its name and numbers; returns the area for the bars.
func _box(rect: Rect2, title: String, numbers: String) -> Rect2:
	draw_rect(rect, BACK)
	var font := UiTheme.font()
	var font_size := UiTheme.FONT_SIZE / 2
	draw_string(font, rect.position + Vector2(2 * P, font_size + P), title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
	draw_string(font, rect.position + Vector2(0, font_size + P), numbers, HORIZONTAL_ALIGNMENT_RIGHT,
		rect.size.x - 2 * P, font_size, Color(1, 1, 1, 0.8))
	var top := font_size + 3 * P
	return Rect2(rect.position + Vector2(P, top), rect.size - Vector2(2 * P, top + P))


## A horizontal line at `value` of a scale up to `top`, named.
func _guide(area: Rect2, value: float, top: float, color: Color, name: String) -> void:
	if value > top:
		return
	var y := area.end.y - area.size.y * value / top
	draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), color, 1.0)
	draw_string(UiTheme.font(), Vector2(area.position.x + P, y - P), name, HORIZONTAL_ALIGNMENT_LEFT, -1,
		UiTheme.FONT_SIZE / 2, color)


func _bar_width(area: Rect2) -> float:
	return area.size.x / SAMPLES


func _highest(list: Array, floor_value: float) -> float:
	var top := floor_value
	for v: float in list:
		top = maxf(top, v)
	return top


func _draw_frame(rect: Rect2) -> void:
	var latest: float = _frame[-1] if not _frame.is_empty() else 0.0
	var top := _highest(_frame, 40.0)
	var area := _box(rect, "Frame", "%.1f ms, max %.1f" % [latest, _highest(_frame, 0.0)])
	var w := _bar_width(area)
	var start := area.end.x - _frame.size() * w
	for i in _frame.size():
		var v := _frame[i]
		var color := GOOD if v <= 16.7 else (SLOW if v <= 33.3 else BAD)
		var h := area.size.y * minf(v / top, 1.0)
		draw_rect(Rect2(start + i * w, area.end.y - h, maxf(w, 1.0), h), color)
	_guide(area, 16.7, top, GUIDE, "60")
	_guide(area, 33.3, top, GUIDE, "30")


func _draw_tick(rect: Rect2) -> void:
	var latest: float = _tick[-1] if not _tick.is_empty() else 0.0
	var top := _highest(_tick, 60.0)
	var area := _box(rect, "Tick", "%.2f ms, %.1f TPS" % [latest, TickLoop.measured_tps])
	var w := _bar_width(area)
	var start := area.end.x - _tick.size() * w
	for i in _tick.size():
		var v := _tick[i]
		var color := GOOD if v <= 25.0 else (SLOW if v <= 50.0 else BAD)
		var h := maxf(area.size.y * minf(v / top, 1.0), 1.0)
		draw_rect(Rect2(start + i * w, area.end.y - h, maxf(w, 1.0), h), color)
	_guide(area, 50.0, top, BAD, "50 ms")


func _draw_world(rect: Rect2) -> void:
	var top := 8.0
	var latest := 0.0
	for parts: Array in _world:
		var sum := 0.0
		for v: float in parts:
			sum += v
		top = maxf(top, sum)
		latest = sum
	var area := _box(rect, "World (main thread)", "%.1f ms" % latest)
	var w := _bar_width(area)
	var start := area.end.x - _world.size() * w
	for i in _world.size():
		var y := area.end.y
		var parts: Array = _world[i]
		for k in parts.size():
			var h := area.size.y * minf(float(parts[k]) / top, 1.0)
			if h > 0.0:
				draw_rect(Rect2(start + i * w, y - h, maxf(w, 1.0), h), WORLD_COLORS[k])
				y -= h
	_legend(area, ["stream", "gen", "light", "mesh", "cull"], WORLD_COLORS)
	_guide(area, 16.7, top, GUIDE, "16.7")


func _draw_jobs(rect: Rect2) -> void:
	var top := 4.0
	for counts: Array in _jobs:
		for v: float in counts:
			top = maxf(top, v)
	var latest: Array = _jobs[-1] if not _jobs.is_empty() else [0.0, 0.0, 0.0]
	var area := _box(rect, "Chunk jobs", "%d / %d / %d" % [int(latest[0]), int(latest[1]), int(latest[2])])
	var step := area.size.x / float(SLOW_SAMPLES - 1)
	var start := area.end.x - (_jobs.size() - 1) * step
	for k in 3:
		var points := PackedVector2Array()
		for i in _jobs.size():
			points.append(Vector2(start + i * step, area.end.y - area.size.y * float(_jobs[i][k]) / top))
		if points.size() > 1:
			draw_polyline(points, JOB_COLORS[k], float(P) / 2.0)
	_legend(area, ["gen", "light", "mesh"], JOB_COLORS)


func _draw_memory(rect: Rect2) -> void:
	var latest: float = _memory[-1] if not _memory.is_empty() else 0.0
	var low := latest
	var high := latest
	for v: float in _memory:
		low = minf(low, v)
		high = maxf(high, v)
	var area := _box(rect, "Memory", "%d MB, max %d" % [roundi(latest), roundi(high)])
	var span := maxf(high - low, 16.0)
	var base := low - span * 0.1
	var step := area.size.x / float(SLOW_SAMPLES - 1)
	var start := area.end.x - (_memory.size() - 1) * step
	var points := PackedVector2Array()
	for i in _memory.size():
		points.append(Vector2(start + i * step, area.end.y - area.size.y * clampf((_memory[i] - base) / (span * 1.2), 0.0, 1.0)))
	if points.size() > 1:
		draw_polyline(points, Color8(120, 200, 255), float(P) / 2.0)


## Small colored names in the area's top right.
func _legend(area: Rect2, names: Array, colors: Array) -> void:
	var font := UiTheme.font()
	var font_size := UiTheme.FONT_SIZE / 2
	var x := area.end.x
	for k in range(names.size() - 1, -1, -1):
		var text: String = names[k]
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		x -= width + 2 * P
		draw_string(font, Vector2(x, area.position.y + font_size), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colors[k])
