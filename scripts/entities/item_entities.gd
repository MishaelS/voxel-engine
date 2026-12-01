class_name ItemEntities
extends Node3D
## Dropped items like the classic game: what breaking a block gives, what
## the player throws (Q) or loses on death.
## - Blocks are drawn as small spinning cubes, items as flat pictures
##   facing the camera; bigger stacks show 2..4 copies. They bob up and
##   down and take the light where they lie.
## - Physics per game tick: gravity 0.04, drag 0.98, friction on the
##   ground, they float up in water and are pushed out of blocks.
## - The player picks them up when close (after a short delay: 10 ticks
##   for drops, 40 for thrown items); they fly to the player. Equal items
##   lying together merge into one stack. After 5 minutes they disappear.
## - An item lying still is asleep (item.rest): no physics, no lava or fire
##   checks, until the block it is in or the one under it changes (and a
##   full look every REST_CHECK ticks); only items that moved look for a
##   stack to merge with; the light on an item is taken a few times a
##   second and set on its meshes only when it changed. A few hundred items
##   on the ground cost almost nothing (20 us an item a tick before).
## - Only the items of loaded columns are here. One whose column is not
##   loaded waits (`_parked`, by column: no node, no tick, not getting
##   older) and comes back when the column loads.

const GRAVITY := 0.04
const DRAG := 0.98
const HALF := 0.125           # half size of the item's box
const PICKUP_DELAY := 10
const THROW_PICKUP_DELAY := 40
const LIFETIME := 6000        # ticks (5 minutes)
const PICKUP_TICKS := 3       # flying to the player
const MERGE_DISTANCE := 0.5
const BLOCK_SCALE := 0.25
const ITEM_SIZE := 0.5
## A sleeping item is looked at in full once in this many ticks.
const REST_CHECK := 20
## An item's light is taken once in this many ticks (each its own turn).
const LIGHT_EVERY := 5

var world: VoxelWorld
var player: Player

var _items: Array[Dictionary] = [] # {id, count, damage, pos, prev, vel, age, delay, node, ground, picked}
## Column -> [[id, count, damage, position, age], ...] of the items waiting
## there for it to load.
var _parked := {}
## An item is looked at for its column having gone once in this many ticks.
const PARK_CHECK := 20
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	TickLoop.add_listener(_tick, TickLoop.Phase.ENTITIES)
	_shadows = BlobShadow.new()
	add_child(_shadows)


## Beta's small round shadows under the items (BlobShadow, all in one
## mesh): the nearest SHADOWS_MAX within its reach.
const SHADOW_SIZE := 0.15
const SHADOWS_MAX := 48
var _shadows: BlobShadow


func _exit_tree() -> void:
	TickLoop.remove_listener(_tick)


## Whether a dropped item lies inside `box` (wooden pressure plates).
func any_in(box: AABB) -> bool:
	for item in _items:
		if item.picked < 0 and box.has_point(item.pos):
			return true
	return false


func count() -> int:
	return _items.size()


## Drops an item stack at `position` (its middle) with `velocity`.
func spawn(id: int, item_count: int, position: Vector3, velocity: Vector3 = Vector3.ZERO,
		pickup_delay: int = PICKUP_DELAY, damage: int = 0) -> void:
	if id == Blocks.AIR or item_count <= 0:
		return
	if world and world.remote:
		# A network client: the host's world has the items (Net).
		Net.send_item(id, item_count, position, velocity, damage, pickup_delay)
		return
	var item := {
		"id": id, "count": item_count, "damage": damage, "pos": position, "prev": position,
		"vel": velocity, "age": 0, "delay": pickup_delay, "ground": false, "picked": -1,
		"spin": _rng.randf() * TAU, "rest": false, "fresh": true, "light": -1.0, "shown": -2.0,
	}
	item.node = _make_node(item)
	_items.append(item)


## Drops what breaking a block gives, from the block's cell, like the classic
## game: a random spot inside the block and a small random push.
func drop_from_block(pos: Vector3i, id: int, item_count: int, damage: int = 0) -> void:
	# The game's way: near the middle of the block (a quarter block either
	# way), a small random push and 0.2 up.
	var position := Vector3(pos) + Vector3(0.5 + _rng.randf_range(-0.25, 0.25), 0.5 + _rng.randf_range(-0.25, 0.25), 0.5 + _rng.randf_range(-0.25, 0.25))
	var velocity := Vector3(_rng.randf_range(-0.1, 0.1), 0.2, _rng.randf_range(-0.1, 0.1))
	spawn(id, item_count, position, velocity, PICKUP_DELAY, damage)


## Throws an item from the player's eyes along the look direction (Q).
func throw_from(eye: Vector3, look: Vector3, id: int, item_count: int, damage: int = 0) -> void:
	# The game's throw: 0.3 along the look, 0.1 up, a small random push.
	var angle := _rng.randf() * TAU
	var push := _rng.randf() * 0.02
	var velocity := look * 0.3 + Vector3(cos(angle) * push, 0.1 + (_rng.randf() - _rng.randf()) * 0.1, sin(angle) * push)
	spawn(id, item_count, eye - Vector3(0, 0.3, 0), velocity, THROW_PICKUP_DELAY, damage)


## Scatters items around a point (the player's death, a broken chest).
func scatter(position: Vector3, id: int, item_count: int, damage: int = 0) -> void:
	var angle := _rng.randf() * TAU
	var speed := _rng.randf() * 0.5
	var velocity := Vector3(-sin(angle) * speed, 0.2, cos(angle) * speed) * 0.4
	spawn(id, item_count, position, velocity, THROW_PICKUP_DELAY, damage)


func clear() -> void:
	for item in _items:
		(item.node as Node).queue_free()
	_items.clear()
	_parked.clear()


## For the save: [[id, count, damage, position, age], ...].
func save_state() -> Array:
	var result := [Items.FIRST_ITEM] # the item numbering of this save
	for item in _items:
		if item.picked < 0:
			result.append([item.id, item.count, item.damage, item.pos, item.age])
	for entries: Array in _parked.values():
		result.append_array(entries)
	return result


## Every saved item waits for its column to load (column_loaded).
func load_state(saved: Array) -> void:
	var base := Items.OLD_FIRST_ITEM
	for entry: Variant in saved:
		if entry is int:
			base = entry
			continue
		if not (entry is Array) or (entry as Array).size() < 5 or not (entry[0] is int or entry[0] is float):
			continue # (a damaged entry: skipped)
		var id := Items.from_save(int(entry[0]), base)
		if Items.exists(id):
			_park_entry([id, entry[1], entry[2], entry[3], entry[4]])
	if world:
		for column: Vector2i in _parked.keys():
			if world.is_column_loaded(column):
				column_loaded(column)


func parked_count() -> int:
	var total := 0
	for entries: Array in _parked.values():
		total += entries.size()
	return total


func _park_entry(entry: Array) -> void:
	var column := EntityManager.column_of(entry[3])
	if not _parked.has(column):
		_parked[column] = []
	(_parked[column] as Array).append(entry)


## VoxelWorld: a column has loaded; the items that waited there lie again.
func column_loaded(column: Vector2i) -> void:
	if not _parked.has(column):
		return
	for entry: Array in _parked[column]:
		spawn(entry[0], entry[1], entry[3], Vector3.ZERO, 0, entry[2])
		_items.back().age = entry[4]
	_parked.erase(column)


# --- Simulation --------------------------------------------------------------------

func _tick(tick_index: int) -> void:
	if world and world.remote:
		_puppet_tick()
		return
	var i := 0
	while i < _items.size():
		var item := _items[i]
		item.prev = item.pos
		item.age += 1
		if (tick_index + i) % LIGHT_EVERY == 0 or item.light < 0.0:
			item.light = _brightness(item.pos, null)
		if item.picked >= 0:
			item.picked += 1
			if item.picked >= PICKUP_TICKS:
				(item.node as Node).queue_free()
				_items.remove_at(i)
				continue
		elif item.age >= LIFETIME or (item.pos as Vector3).y < Player.VOID_Y:
			(item.node as Node).queue_free()
			_items.remove_at(i)
			continue
		elif (tick_index + i) % PARK_CHECK == 0 and world and not world.is_column_loaded(EntityManager.column_of(item.pos)):
			# Its column is not loaded (any more): it waits there.
			_park_entry([item.id, item.count, item.damage, item.pos, item.age])
			(item.node as Node).queue_free()
			_items.remove_at(i)
			continue
		elif item.rest and world and (tick_index + i) % REST_CHECK != 0 and _still_resting(item):
			# Asleep: only waits to be picked up.
			item.delay = maxi(item.delay - 1, 0)
			_try_pickup(item)
			if item.rest_here != Blocks.AIR:
				RedstoneComponents.step_on(world, Vector3i((item.pos as Vector3).floor()), true) # wooden plates
		elif world and _in_lava(item.pos):
			# Items burn up in lava: smoke, a flame, embers and a fizz.
			world.particles.burn(item.pos, true)
			Sounds.play("random/fizz", item.pos, 0.4, randf_range(2.0, 2.8))
			(item.node as Node).queue_free()
			_items.remove_at(i)
			continue
		elif world and _in_fire(item.pos):
			# In fire an item burns for a few ticks (flames on it), then is gone
			# like the classic game's (fire hurts its 5 health 1 a tick).
			item.burning = int(item.get("burning", 0)) + 1
			if item.burning % 2 == 1:
				world.particles.torch(item.pos + Vector3(0, 0.1, 0))
			if item.burning >= BURN_TICKS:
				world.particles.burn(item.pos, false)
				Sounds.play("random/fizz", item.pos, 0.3, randf_range(2.0, 2.8))
				(item.node as Node).queue_free()
				_items.remove_at(i)
				continue
			_physics(item)
		else:
			_physics(item)
			item.delay = maxi(item.delay - 1, 0)
			_try_pickup(item)
			if world and item.ground:
				RedstoneComponents.step_on(world, Vector3i((item.pos as Vector3).floor()), true) # wooden plates
			_fall_asleep(item)
		i += 1
	if tick_index % 10 == 0:
		_merge()


## An item lying still on the ground goes to sleep, remembering the block
## it is in and the one under it (a change of either wakes it).
func _fall_asleep(item: Dictionary) -> void:
	var velocity: Vector3 = item.vel
	item.rest = false
	# (floating at the top of still water counts as lying: it only bobs there)
	var floating: bool = item.get("wet", false) and velocity.length_squared() < 1e-4
	if world == null or not (item.ground or floating) or velocity.x * velocity.x + velocity.z * velocity.z > 1e-6 \
			or (not floating and (item.pos as Vector3).distance_squared_to(item.prev) > 1e-8):
		item.fresh = true # (moving: may come to lie by a stack to merge with)
		return
	var position: Vector3 = item.pos
	item.vel = Vector3.ZERO
	item.rest = true
	item.rest_here = world.get_block(Vector3i(position.floor()))
	item.rest_under = world.get_block(Vector3i(floori(position.x), floori(position.y - HALF - 0.01), floori(position.z)))


func _still_resting(item: Dictionary) -> bool:
	var position: Vector3 = item.pos
	return world.get_block(Vector3i(position.floor())) == item.rest_here \
		and world.get_block(Vector3i(floori(position.x), floori(position.y - HALF - 0.01), floori(position.z))) == item.rest_under


func _physics(item: Dictionary) -> void:
	if world == null or not world.is_inside(Vector3i((item.pos as Vector3).floor())):
		return # the ground is not loaded: wait
	var velocity: Vector3 = item.vel
	var position: Vector3 = item.pos
	item.wet = false
	if _box_blocked(position):
		# Inside a block: pushed out upward.
		position.y += 0.1
		velocity = Vector3.ZERO
	elif _in_water(position):
		item.wet = true
		velocity.y = velocity.y * 0.8 + 0.01 # floats up slowly
		velocity.x *= 0.9
		velocity.z *= 0.9
		# Carried along by the current, like the classic game.
		var flow := LiquidBehavior.flow_vector(world, Vector3i(position.floor()))
		if flow.length_squared() > 1e-6:
			velocity += flow.normalized() * 0.014
	else:
		velocity.y -= GRAVITY
	var on_ground := false
	for axis in [1, 0, 2]:
		var next := position
		next[axis] += velocity[axis]
		if _box_blocked(next):
			if axis == 1 and velocity.y < 0.0:
				on_ground = true
				# Rest on the top of what holds it (beds are lower): the highest
				# under any of its four bottom corners, so an item on the edge
				# of a block isn't set down into it (and pushed out up, falling
				# again, over and over).
				var top := _support_top(position, next.y - HALF)
				if top > -INF and top <= position.y - HALF + 1e-3:
					position.y = top + HALF
			velocity[axis] = 0.0
		else:
			position = next
	velocity *= DRAG
	if on_ground:
		velocity.x *= 0.6
		velocity.z *= 0.6
		velocity.y *= -0.5
	item.vel = velocity
	item.pos = position
	item.ground = on_ground


## The highest top of the blocks under the item's bottom corners at height
## `bottom_y` (-INF if none of them holds anything).
func _support_top(center: Vector3, bottom_y: float) -> float:
	var best := -INF
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var x: float = center.x + corner.x * (HALF - 0.001)
		var z: float = center.z + corner.y * (HALF - 0.001)
		var cell := Vector3i(floori(x), floori(bottom_y), floori(z))
		var id := world.get_block(cell)
		if Blocks.blocks_point(id, Vector3(x, bottom_y, z) - Vector3(cell)):
			best = maxf(best, cell.y + Blocks.top_at(id, x - cell.x, z - cell.z))
	return best


func _box_blocked(center: Vector3) -> bool:
	for corner in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(-1, -1, 1), Vector3(1, -1, 1),
			Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(-1, 1, 1), Vector3(1, 1, 1)]:
		var point: Vector3 = center + corner * (HALF - 0.001)
		var cell := Vector3i(point.floor())
		var id := world.get_block(cell)
		if Blocks.blocks_point(id, point - Vector3(cell)):
			return true
	return false


## Below the water's surface (flowing water is lower: items float on it,
## not up to the top of its block).
func _in_water(center: Vector3) -> bool:
	var cell := Vector3i(center.floor())
	var id := world.get_block(cell)
	if Blocks.dry_table[id] >= 0:
		return true # water in a block: full
	if Blocks.liquid_table[id] == 0 or Blocks.family_of(id) != "water":
		return false
	return center.y < LiquidBehavior.surface_height(world, cell)


## Ticks an item lasts in fire.
const BURN_TICKS := 5


func _in_fire(center: Vector3) -> bool:
	return Blocks.family_of(world.get_block(Vector3i(center.floor()))) == "fire"


func _in_lava(center: Vector3) -> bool:
	var id := world.get_block(Vector3i(center.floor()))
	return Blocks.liquid_table[id] == 1 and Blocks.family_of(id) == "lava"


func _try_pickup(item: Dictionary) -> void:
	if player == null or player.dead or item.delay > 0:
		return
	var feet := player.global_position
	var position: Vector3 = item.pos
	# The player's box grown by 1 block sideways (like the classic game).
	if absf(position.x - feet.x) > Player.HALF_WIDTH + 1.0 + HALF \
			or absf(position.z - feet.z) > Player.HALF_WIDTH + 1.0 + HALF \
			or position.y + HALF < feet.y - 0.5 or position.y - HALF > feet.y + Player.HEIGHT + 0.5:
		return
	var arrows: bool = item.id == Items.id_of("arrow")
	var quiver_room := Quiver.room(player.inventory) if arrows else 0
	var room := player.inventory.room_for(item.id, item.damage) + quiver_room
	if room <= 0:
		return
	var taken := mini(room, item.count)
	# Arrows fill a quiver first (Quiver), the rest go in as usual.
	var left := Quiver.store(player.inventory, taken) if arrows else taken
	if left > 0:
		player.inventory.add(item.id, left, item.damage)
	Stats.picked_up(item.id)
	# The classic pickup "pop", a little different every time.
	Sounds.play("random/pop", null, 0.2, ((randf() - randf()) * 0.7 + 1.0) * 2.0)
	item.count -= taken
	if item.count <= 0:
		item.picked = 0 # fly to the player, then disappear
	else:
		_update_copies(item)


## A creature picks up one item lying in `box` that `wants` (id -> bool)
## takes (Mob: armor, weapons); returns {id, damage}, empty if none.
func take_one(box: AABB, wants: Callable) -> Dictionary:
	for i in _items.size():
		var item := _items[i]
		if item.picked >= 0 or item.delay > 0:
			continue
		if not box.grow(HALF).has_point(item.pos) or not wants.call(item.id):
			continue
		item.count -= 1
		if item.count <= 0:
			(item.node as Node).queue_free()
			_items.remove_at(i)
		else:
			_update_copies(item)
		return {"id": item.id, "damage": item.damage}
	return {}


## Where the items are drawn this frame (debug hitboxes, HitboxView).
func positions() -> PackedVector3Array:
	var result := PackedVector3Array()
	for item in _items:
		if item.picked < 0 and is_instance_valid(item.node):
			result.append((item.node as Node3D).global_position)
	return result


## Equal stacks lying close together become one. Only an item that moved
## since the last look ("fresh") looks for partners, among the items of
## its kind (stacks lying still have nothing new to find).
func _merge() -> void:
	var fresh: Array[int] = []
	for a in _items.size():
		var item := _items[a]
		if item.get("fresh", true) and item.picked < 0 and item.count > 0:
			fresh.append(a)
	if fresh.is_empty():
		return
	var kinds := {} # id and damage -> indices
	for a in _items.size():
		var item := _items[a]
		if item.picked >= 0 or item.count <= 0:
			continue
		var key: int = int(item.id) * 65536 + int(item.damage)
		if not kinds.has(key):
			kinds[key] = PackedInt32Array()
		(kinds[key] as PackedInt32Array).append(a)
	for a in fresh:
		var first := _items[a]
		if first.rest:
			first.fresh = false # (lying still now: looked once more, then no more)
		if first.count <= 0:
			continue
		var stack := Items.max_stack(first.id)
		if first.count >= stack:
			continue
		var position: Vector3 = first.pos
		for b: int in kinds[int(first.id) * 65536 + int(first.damage)]:
			if b == a:
				continue
			var second := _items[b]
			if second.count <= 0 or first.count + second.count > stack:
				continue
			if position.distance_squared_to(second.pos) > MERGE_DISTANCE * MERGE_DISTANCE:
				continue
			first.count += second.count
			first.delay = maxi(first.delay, second.delay)
			first.age = mini(first.age, second.age)
			second.count = 0
			second.age = LIFETIME # removed on the next tick
			second.rest = false
			_update_copies(first)


# --- Drawing ------------------------------------------------------------------------

func _make_node(item: Dictionary) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	item.node = node
	_update_copies(item)
	node.position = item.pos
	return node


## How many copies a stack shows, like the modern game: 1, 2 for more
## than 1, 3 for more than 16, 4 for more than 32, 5 for more than 48.
static func copies_of(count: int) -> int:
	return 1 + int(count > 1) + int(count > 16) + int(count > 32) + int(count > 48)


func _update_copies(item: Dictionary) -> void:
	var node: Node3D = item.node
	var wanted := copies_of(item.count)
	if node.get_child_count() == wanted:
		return
	for child in node.get_children():
		child.queue_free()
	item.shown = -2.0 # (new meshes: lit again)
	item.fresh = true # (its count changed: may merge now)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(item.spin)
	var flat := ItemMeshes.is_flat(item.id)
	for copy in wanted:
		var mesh := MeshInstance3D.new()
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if flat:
			# A thin 3D picture standing upright, the copies one behind the
			# other with a little random shift (the modern game).
			mesh.mesh = ItemMeshes.extruded(item.id, _flat_material(item.id))
			mesh.scale = Vector3.ONE * ITEM_SIZE
			var shift := Vector3.ZERO if copy == 0 else Vector3(rng.randf_range(-0.075, 0.075), rng.randf_range(-0.075, 0.075), 0.0)
			mesh.position = shift + Vector3(-ITEM_SIZE * 0.5, -HALF, -ITEM_SIZE / 32.0 + copy * 0.09375 * ITEM_SIZE)
		else:
			# A small cube; the copies scattered a little around it.
			mesh.mesh = FallingBlocks.block_mesh(item.id)
			mesh.scale = Vector3.ONE * BLOCK_SCALE
			var shift := Vector3.ZERO if copy == 0 else Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15)) * BLOCK_SCALE * 2.0
			mesh.position = shift - Vector3.ONE * BLOCK_SCALE * 0.5
		node.add_child(mesh)


static var _flat_materials := {} # atlas path -> ShaderMaterial


static func _flat_material(id: int) -> ShaderMaterial:
	var path := ItemMeshes.atlas_path(id)
	if not _flat_materials.has(path):
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/item_world.gdshader")
		material.set_shader_parameter("items", ItemMeshes.atlas_texture(id))
		_flat_materials[path] = material
	return _flat_materials[path]


## Like the game: the item bobs (0.1 up and down, every 10 ticks a radian)
## and turns around (a radian every 20 ticks); flying to the player when
## picked up.
func _process(_delta: float) -> void:
	var alpha := TickLoop.alpha
	var spots := []
	var camera := get_viewport().get_camera_3d()
	var reach := BlobShadow.FADE_DISTANCE * BlobShadow.FADE_DISTANCE
	for item in _items:
		var node: Node3D = item.node
		var position: Vector3 = item.pos if item.get("rest", false) else (item.prev as Vector3).lerp(item.pos, alpha)
		if item.picked >= 0 and player:
			var t := clampf((item.picked + alpha) / PICKUP_TICKS, 0.0, 1.0)
			position = position.lerp(player.global_position + Vector3(0, 0.8, 0), t)
		var age := float(item.age) + alpha
		var bob := sin(age / 10.0 + item.spin) * 0.1 + 0.1
		node.position = position + Vector3(0, bob, 0)
		if camera and spots.size() < SHADOWS_MAX and item.picked < 0 \
				and camera.global_position.distance_squared_to(position) < reach:
			spots.append([position, SHADOW_SIZE])
		node.rotation.y = age / 20.0 + item.spin
		# The light where it lies (taken in the ticks, set when it changed):
		# flat items (brightness) and small blocks (entity_light) alike.
		var brightness: float = item.get("light", -1.0)
		if brightness < 0.0:
			brightness = _brightness(position, null)
			item.light = brightness
		if brightness != item.get("shown", -2.0):
			item.shown = brightness
			var parameter := "brightness" if ItemMeshes.is_flat(item.id) else "entity_light"
			for child in node.get_children():
				(child as GeometryInstance3D).set_instance_shader_parameter(parameter, brightness)
	if _shadows:
		_shadows.lay(world, spots)


func _brightness(point: Vector3, _atmosphere: Atmosphere) -> float:
	return world.brightness_at(point) if world else 1.0

# --- Network (Net) ------------------------------------------------------------------------

## Host: the items on the ground (not being picked up) for the snapshots.
func net_items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in _items:
		if item.picked < 0:
			result.append(item)
	return result


## Host: a client picks up item `nid` near `at`: [id, count, damage] it
## gets, or [] (gone, still waiting to be picked up, too far).
func take_for_network(nid: int, at: Vector3) -> Array:
	for item in _items:
		if item.get("nid", 0) != nid or item.picked >= 0 or item.delay > 0:
			continue
		if (item.pos as Vector3).distance_to(at + Vector3(0, 0.9, 0)) > 3.0:
			return []
		item.picked = 0 # flies off and goes
		return [item.id, item.count, item.damage]
	return []


## Client: the host's items near the player: [nid, id, count, damage, pos]
## each, and the numbers of those gone.
func apply_net_items(items: Array, gone: PackedInt32Array) -> void:
	var by_nid := {}
	for item in _items:
		by_nid[item.get("nid", 0)] = item
	for entry: Array in items:
		var item: Dictionary = by_nid.get(entry[0], {})
		if item.is_empty():
			item = {"id": entry[1], "count": entry[2], "damage": entry[3], "pos": entry[4], "prev": entry[4],
				"vel": Vector3.ZERO, "age": 0, "delay": 0, "ground": false, "picked": -1, "spin": _rng.randf() * TAU,
				"nid": entry[0], "target": entry[4], "asked": false}
			item.node = _make_node(item)
			_items.append(item)
		else:
			item.target = entry[4]
			item.steps = Entity.NET_STEPS
			if item.count != entry[2]:
				item.count = entry[2]
				_update_copies(item)
	for nid in gone:
		var item: Dictionary = by_nid.get(nid, {})
		if not item.is_empty() and item.picked < 0:
			item.picked = 0 # (gone: picked up by someone, burnt, merged...)


## Client: each tick the copies move to where the host has them; the ones
## the player walks over are asked for (Net.send_pickup).
func _puppet_tick() -> void:
	var i := 0
	while i < _items.size():
		var item := _items[i]
		item.prev = item.pos
		item.age += 1
		if (item.age + i) % LIGHT_EVERY == 0:
			item.light = _brightness(item.pos, null)
		if item.picked >= 0:
			item.picked += 1
			if item.picked >= PICKUP_TICKS:
				(item.node as Node).queue_free()
				_items.remove_at(i)
				continue
		else:
			# (over the ticks left to the snapshot, like creatures: Entity.puppet_tick)
			var target: Vector3 = item.get("target", item.pos)
			var steps := int(item.get("steps", 0))
			item.pos = (item.pos as Vector3).lerp(target, 1.0 / steps if steps > 1 and (item.pos as Vector3).distance_to(target) < Entity.NET_SNAP else 1.0)
			item.steps = maxi(steps - 1, 0)
			if item.age - int(item.get("asked_at", -100)) > 20 and player and not player.dead and _near_player(item) \
					and player.inventory.room_for(item.id, item.damage) > 0:
				item.asked_at = item.age # (asked again a second later if the host said no)
				Net.send_pickup(item.nid)
		i += 1


func _near_player(item: Dictionary) -> bool:
	var feet := player.global_position
	var position: Vector3 = item.pos
	return absf(position.x - feet.x) <= Player.HALF_WIDTH + 1.0 + HALF \
		and absf(position.z - feet.z) <= Player.HALF_WIDTH + 1.0 + HALF \
		and position.y + HALF >= feet.y - 0.5 and position.y - HALF <= feet.y + Player.HEIGHT + 0.5
