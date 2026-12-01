class_name Painting
extends Entity
## Paintings like the classic game (EntityPainting): right-clicking the side
## of a block with a painting hangs one there, picked at random among the
## pictures that fit (solid wall behind every block of it, nothing in front,
## no other painting in the way). Hitting it, or losing the wall behind,
## drops it as an item. Our own pictures, at the places of Beta 1.7.3's in
## art/kz.png (a texture pack's kz.png shows its pictures), 1x1 to 4x4 blocks.

const ATLAS := "res://assets/textures/art/kz.png"
## name -> [width, height (blocks), cell x, cell y (16 px cells)].
const ARTS := {
	"sunrise": [1, 1, 0, 0], "lake": [1, 1, 1, 0], "flower": [1, 1, 2, 0], "tower": [1, 1, 3, 0],
	"moon": [1, 1, 4, 0], "forest_path": [1, 1, 5, 0], "star": [1, 1, 6, 0],
	"hills": [2, 1, 0, 2], "sea": [2, 1, 2, 2], "desert": [2, 1, 4, 2], "road": [2, 1, 6, 2], "clouds": [2, 1, 8, 2],
	"waterfall": [1, 2, 0, 4], "tree": [1, 2, 1, 4],
	"mountain": [2, 2, 0, 8], "village": [2, 2, 2, 8], "storm": [2, 2, 4, 8], "garden": [2, 2, 6, 8],
	"panorama": [4, 2, 0, 6], "river_valley": [4, 3, 12, 4], "night_sky": [4, 4, 0, 12], "volcano": [4, 4, 4, 12],
	# Beta's places the game has no picture for: hung when a texture pack's
	# kz.png has one there.
	"spare_2x2": [2, 2, 8, 8], "spare_4x3": [4, 3, 12, 7], "spare_4x4": [4, 4, 8, 12],
}
const SPARE: Array[String] = ["spare_2x2", "spare_4x3", "spare_4x4"]
static var _empty := {} # spare pictures the texture has nothing at

## Paintings of the texture packs on, besides ours (the game has none of
## them): a pack's art/<name>.png or painting/<name>.png, one picture a
## painting (the modern games' layout), its size in blocks by its pixels
## (16 a block, or the pack's terrain.png tile size), 1 to 4 blocks a side.
## Named "pack:<name>"; the first pack on that has a name wins. Hung among
## ours. A painting of a pack taken off stays hung, blank (its size kept),
## and shows again when the pack is back.
const PACK_PREFIX := "pack:"
const PACK_FOLDERS: Array[String] = ["art/", "painting/"]
## Files there that are not paintings (Beta's atlas, the back of them).
const NOT_PAINTINGS: Array[String] = ["kz", "back", "backing"]
static var _pack_arts := {} # "pack:<name>" -> [width, height, Texture2D]
static var _pack_arts_taken := false
static var _pack_back: Texture2D # a pack's back of the paintings, if it has one
## Sizes of paintings saved with a picture no pack on has now.
static var _saved_sizes := {}


## The packs' paintings (taken once, like the packs themselves).
static func pack_arts() -> Dictionary:
	if _pack_arts_taken:
		return _pack_arts
	_pack_arts_taken = true
	for pack in TexturePacks.active():
		var path: String = TexturePacks.packs().get(pack, "")
		var terrain := TexturePacks._image_from(TexturePacks._read(path, "terrain.png")) if path != "" else null
		var block := maxi(terrain.get_width() / 16, 1) if terrain else 16
		for folder in PACK_FOLDERS:
			for file: String in TexturePacks.files_in(pack, folder):
				var inside: String = file.trim_prefix(folder)
				if "/" in inside or inside.get_extension().to_lower() != "png":
					continue
				var name := inside.get_basename()
				var image := TexturePacks.pack_image(file, pack)
				if image == null:
					continue
				if name in NOT_PAINTINGS:
					if name != "kz" and _pack_back == null:
						_pack_back = ImageTexture.create_from_image(image)
					continue
				var key := PACK_PREFIX + name
				var w := roundi(float(image.get_width()) / block)
				var h := roundi(float(image.get_height()) / block)
				if _pack_arts.has(key) or w < 1 or h < 1 or w > 4 or h > 4:
					continue
				_pack_arts[key] = [w, h, ImageTexture.create_from_image(image)]
	return _pack_arts


## A picture's size in blocks: [width, height].
static func _size(name: String) -> Array:
	if ARTS.has(name):
		return ARTS[name]
	if pack_arts().has(name):
		return pack_arts()[name]
	return _saved_sizes.get(name, [1, 1])


## Every picture that can be hung now.
static func _all_names() -> Array:
	var names: Array = ARTS.keys()
	names.append_array(pack_arts().keys())
	return names


## Whether a picture can be hung (the spare places: only with a picture there).
static func _drawn(name: String) -> bool:
	if not name in SPARE:
		return true # (ours, or a pack's)
	if not _empty.has(name):
		var size: Array = _size(name)
		var image := TexturePacks.load_image(ATLAS)
		var cell := image.get_size().x / 16
		var rect := Rect2i(int(size[2]) * cell, int(size[3]) * cell, int(size[0]) * cell, int(size[1]) * cell)
		_empty[name] = image.get_region(rect).is_invisible()
	return not _empty[name]
const DEPTH := 1.0 / 16.0

static var _materials := {} # Texture2D -> its ShaderMaterial

var art := "sunrise"
## The direction it faces (away from the wall): one of the 4 horizontals.
var facing := Vector3i(0, 0, 1)
## The block in front of the wall at its lower left (seen from the front).
var anchor := Vector3i.ZERO

var _check := 0


## Hangs a painting on the face `normal` of the wall block `wall`, or
## returns null if no picture fits there.
static func hang(world: VoxelWorld, wall: Vector3i, normal: Vector3i) -> Painting:
	if normal.y != 0 or normal == Vector3i.ZERO:
		return null
	var fitting: Array[String] = []
	for name: String in _all_names():
		if _drawn(name) and _fits(world, name, wall + normal, normal):
			fitting.append(name)
	if fitting.is_empty():
		return null
	var painting := Painting.new()
	painting.art = fitting[randi_range(0, fitting.size() - 1)]
	painting.facing = normal
	painting.anchor = _anchor_for(painting.art, wall + normal, normal)
	world.entities.spawn(painting, painting._center())
	return painting


## The blocks right of the front, seen from the front.
static func _right_of(normal: Vector3i) -> Vector3i:
	return Vector3i(-normal.z, 0, normal.x)


## Centered on the clicked block like the game (wider ones lean left).
static func _anchor_for(name: String, front: Vector3i, normal: Vector3i) -> Vector3i:
	var size: Array = _size(name)
	var right := _right_of(normal)
	return front - right * ((int(size[0]) - 1) / 2) - Vector3i(0, (int(size[1]) - 1) / 2, 0)


static func _fits(world: VoxelWorld, name: String, front: Vector3i, normal: Vector3i, except: Painting = null) -> bool:
	var size: Array = _size(name)
	var anchor_cell := _anchor_for(name, front, normal)
	var right := _right_of(normal)
	for x in int(size[0]):
		for y in int(size[1]):
			var cell := anchor_cell + right * x + Vector3i(0, y, 0)
			var behind := world.get_block(cell - normal)
			if Blocks.collides_table[behind] == 0 or Blocks.liquid_table[behind] == 1:
				return false
			var here := world.get_block(cell)
			if here != Blocks.AIR and Blocks.collides_table[here] == 1:
				return false
			for other in world.entities.all():
				if other is Painting and other != except and not other.removed and (other as Painting).covers(cell):
					return false
	return true


## Whether it hangs in front of `cell`.
func covers(cell: Vector3i) -> bool:
	var size: Array = _size(art)
	var local := cell - anchor
	var right := _right_of(facing)
	var along := local.x * right.x + local.z * right.z
	return local - right * along == Vector3i(0, local.y, 0) and along >= 0 and along < int(size[0]) \
		and local.y >= 0 and local.y < int(size[1])


## The middle of its back, against the wall (the node's place).
func _center() -> Vector3:
	var size: Array = _size(art)
	var right := Vector3(_right_of(facing))
	return Vector3(anchor) + Vector3(0.5, 0, 0.5) - Vector3(facing) * 0.5 + right * (float(size[0]) / 2.0 - 0.5) \
		+ Vector3(0, float(size[1]) / 2.0, 0)


func type_name() -> String:
	return "painting"


func _ready() -> void:
	gravity = 0.0
	_build()


static func _material_of(texture: Texture2D) -> ShaderMaterial:
	if not _materials.has(texture):
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/mob.gdshader")
		material.set_shader_parameter("skin", texture)
		_materials[texture] = material
	return _materials[texture]


func _build() -> void:
	for child in get_children():
		child.queue_free()
	var size: Array = _size(art)
	var w := float(size[0])
	var h := float(size[1])
	# The front: ours in kz.png, a pack's its own picture, a pack's that is
	# not on now: blank (the back). [texture, rect in it, texture's size].
	var atlas := TexturePacks.load_texture(ATLAS)
	var back: Array = [atlas, Rect2(192, 0, 16, 16), Vector2(256, 256)] # (Beta's back of the pictures)
	if _pack_back:
		back = [_pack_back, Rect2(Vector2.ZERO, _pack_back.get_size()), _pack_back.get_size()]
	var front: Array = back
	if ARTS.has(art):
		front = [atlas, Rect2(float(size[2]) * 16.0, float(size[3]) * 16.0, w * 16.0, h * 16.0), Vector2(256, 256)]
	elif pack_arts().has(art):
		var picture: Texture2D = pack_arts()[art][2]
		front = [picture, Rect2(Vector2.ZERO, picture.get_size()), picture.get_size()]
	# Built facing +Z, then turned to its facing.
	var x0 := -w / 2.0
	var x1 := w / 2.0
	var y0 := -h / 2.0
	var y1 := h / 2.0
	var faces := [
		[[Vector3(x0, y1, DEPTH), Vector3(x1, y1, DEPTH), Vector3(x1, y0, DEPTH), Vector3(x0, y0, DEPTH)], Vector3.BACK, front],
		[[Vector3(x1, y1, 0), Vector3(x0, y1, 0), Vector3(x0, y0, 0), Vector3(x1, y0, 0)], Vector3.FORWARD, back],
		[[Vector3(x0, y1, 0), Vector3(x1, y1, 0), Vector3(x1, y1, DEPTH), Vector3(x0, y1, DEPTH)], Vector3.UP, back],
		[[Vector3(x0, y0, DEPTH), Vector3(x1, y0, DEPTH), Vector3(x1, y0, 0), Vector3(x0, y0, 0)], Vector3.DOWN, back],
		[[Vector3(x0, y1, 0), Vector3(x0, y1, DEPTH), Vector3(x0, y0, DEPTH), Vector3(x0, y0, 0)], Vector3.LEFT, back],
		[[Vector3(x1, y1, DEPTH), Vector3(x1, y1, 0), Vector3(x1, y0, 0), Vector3(x1, y0, DEPTH)], Vector3.RIGHT, back],
	]
	# One surface a texture (the front may be a pack's own picture).
	var mesh := ArrayMesh.new()
	for texture: Texture2D in [front[0], back[0]]:
		if mesh.get_surface_count() > 0 and texture == front[0] and texture == back[0]:
			continue
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		for face: Array in faces:
			var part: Array = face[2]
			if part[0] != texture:
				continue
			var start := vertices.size()
			var rect: Rect2 = part[1]
			var whole: Vector2 = part[2]
			for k in 4:
				vertices.append(face[0][k])
				normals.append(face[1])
				uvs.append((rect.position + rect.size * [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)][k]) / whole)
			indices.append_array([start, start + 1, start + 2, start, start + 2, start + 3])
		if vertices.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material_of(texture))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.rotation.y = atan2(float(facing.x), float(facing.z))
	add_child(instance)


## Hangs still; every 100 ticks checks it still has its wall.
func tick() -> void:
	_prev = Vector3(_x, _y, _z)
	age += 1
	_check += 1
	if _check >= 100:
		_check = 0
		if not _fits(world, art, anchor + _right_of(facing) * ((int(_size(art)[0]) - 1) / 2) + Vector3i(0, (int(_size(art)[1]) - 1) / 2, 0), facing, self):
			drop()


## A thin board on the wall.
func hit_box() -> AABB:
	var size: Array = _size(art)
	var right := Vector3(_right_of(facing)).abs()
	var out := Vector3(facing).abs()
	var extent := right * float(size[0]) + Vector3(0, float(size[1]), 0) + out * DEPTH
	var center := _center() + Vector3(facing) * DEPTH * 0.5
	return AABB(center - extent / 2.0, extent)


## Any hit takes it down.
func damage(_amount: int, _from: Variant = null) -> bool:
	drop()
	return true


func drop() -> void:
	if removed:
		return
	removed = true
	var player := world.player as Player
	if player == null or not player.is_creative():
		world.items.spawn(Items.id_of("painting"), 1, _center() + Vector3(facing) * 0.3)


func _process(_delta: float) -> void:
	global_position = Vector3(_x, _y, _z)
	if world:
		var light := world.brightness_at(_center() + Vector3(facing) * 0.5)
		for child in get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).set_instance_shader_parameter("brightness", light)


func save_state() -> Dictionary:
	var state := super()
	var size: Array = _size(art)
	state.merge({"art": art, "facing": facing, "anchor": anchor, "size": [int(size[0]), int(size[1])]}, true)
	return state


func load_state(state: Dictionary) -> void:
	super(state)
	art = state.get("art", art)
	if not ARTS.has(art) and not str(art).begins_with(PACK_PREFIX):
		art = "sunrise"
	elif not ARTS.has(art) and not pack_arts().has(art):
		# A pack's painting, the pack not on now: kept, blank, its size.
		var size: Array = state.get("size", [1, 1])
		_saved_sizes[art] = [clampi(int(size[0]), 1, 4), clampi(int(size[1]), 1, 4)]
	facing = state.get("facing", facing)
	anchor = state.get("anchor", anchor)
	_build()
