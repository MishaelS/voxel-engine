class_name LiquidBehavior
extends RefCounted
## Flowing water and lava like the classic game (BlockFlowing):
## - every liquid block has a level: 0 = source, 1..7 = flowing, each step
##   away from the source lower, 8 = falling (liquid of the same kind above);
## - when it or a neighbor changes, it ticks after its delay (water 5 ticks,
##   lava 30);
## - flowing liquid takes the level of its highest horizontal neighbor plus
##   a step (water 1: 7 blocks far, lava 2: 3 blocks far), or "falling"
##   under the same liquid, and dries up without a neighbor; water between
##   two sources over solid ground becomes a source (infinite water);
## - it falls into air below; otherwise (or as a source) it spreads to the
##   sides, only toward the nearest drop within 4 blocks if there is one;
##   plants and the small things the game's liquids wash off (torches,
##   redstone dust, repeaters, levers, buttons, rails, snow layers: Beta's
##   non-solid blocks) are washed away in the way (water drops them, lava
##   burns them); sugar cane stands in it like Beta's (washable());
## - lava touching water hardens: a source into obsidian, flowing lava
##   into cobblestone; lava flowing down onto water turns it into stone.
## flow_vector() is the direction the current pushes entities.
## Blocks with water in them (Blocks.wet_of: stairs, slabs, trapdoors, doors,
## fences... like the modern game's waterlogged ones) are water sources
## that stay: water flows out of them, never into them.

const SETTINGS := {
	"water": {"delay": 5, "step": 1, "infinite": true},
	"lava": {"delay": 30, "step": 2, "infinite": false},
}
## Washed away by liquids besides plants (and every torch family).
const WASHED_FAMILIES: Array[String] = ["redstone_wire", "repeater", "lever", "stone_button", "rail",
	"powered_rail", "detector_rail", "snow_layer"]
## Plants liquids flow round, like Beta's (BlockFlowing.blockBlocksFlow).
const KEPT_FAMILIES: Array[String] = ["sugar_cane_block"]
static var _washable := PackedByteArray()

## How far liquid looks for a drop to flow toward.
const SEARCH_DEPTH := 4
const HORIZONTAL: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


static func on_update(world: VoxelWorld, pos: Vector3i) -> void:
	var family := Blocks.family_of(world.get_block(pos))
	if family == "lava" and _harden(world, pos):
		return
	world.schedule_tick(pos, SETTINGS[family].delay)


## Liquid of `family` with the given level (0 source .. 7, 8 falling).
static func liquid_id(family: String, level: int) -> int:
	return Blocks.variant(family, level)


## The level of `family` liquid at pos, -1 if something else is there.
static func level_at(world: VoxelWorld, pos: Vector3i, family: String) -> int:
	var id := world.get_block(pos)
	if Blocks.dry_table[id] >= 0:
		return 0 if family == "water" else -1 # water in a block: a source
	if Blocks.liquid_table[id] == 0 or Blocks.family_of(id) != family:
		return -1
	return Blocks.liquid_level_table[id]


static func scheduled_tick(world: VoxelWorld, pos: Vector3i) -> void:
	var id := world.get_block(pos)
	if Blocks.liquid_table[id] == 0:
		return
	var family := Blocks.family_of(id)
	if family == "lava" and _harden(world, pos):
		return
	var settings: Dictionary = SETTINGS[family]
	var step: int = settings.step
	var level := Blocks.liquid_level_table[id]
	if level > 0:
		# Flowing liquid follows its neighbors.
		var smallest := -1
		var sources := 0
		for offset in HORIZONTAL:
			var other := level_at(world, pos + offset, family)
			if other < 0:
				continue
			if other == 0:
				sources += 1
			var effective := 0 if other >= 8 else other
			if smallest < 0 or effective < smallest:
				smallest = effective
		var new_level := -1 if smallest < 0 else smallest + step
		if new_level >= 8:
			new_level = -1
		if level_at(world, pos + Vector3i.UP, family) >= 0:
			new_level = 8
		if sources >= 2 and settings.infinite:
			var below := world.get_block(pos + Vector3i.DOWN)
			if Blocks.collides_table[below] == 1 or level_at(world, pos + Vector3i.DOWN, family) == 0:
				new_level = 0
		if new_level != level:
			world.set_block(pos, Blocks.AIR if new_level < 0 else liquid_id(family, new_level))
			if new_level < 0:
				return
			level = new_level

	var below := pos + Vector3i.DOWN
	if family == "lava" and level_at(world, below, "water") >= 0:
		world.set_block(below, Blocks.id_of("stone")) # lava onto water
		return
	if _can_flow_into(world, below):
		_flow_into(world, below, family, 8)
	elif level == 0 or _blocks_flow(world, below, family):
		var spread := step if level >= 8 else level + step
		if spread >= 8:
			return
		for offset in _flow_directions(world, pos, family):
			if _can_flow_into(world, pos + offset):
				_flow_into(world, pos + offset, family, spread)


## A block with water in it: its own update (a door losing its ground...),
## then its water ticks after water's delay.
static func wet_update(world: VoxelWorld, pos: Vector3i, own: Callable) -> void:
	if own.is_valid():
		own.call(world, pos)
	if Blocks.dry_table[world.get_block(pos)] >= 0:
		world.schedule_tick(pos, SETTINGS.water.delay)


## The water in a block flows out like a source's: down if it can, else to
## the sides (toward the nearest drop).
static func wet_tick(world: VoxelWorld, pos: Vector3i, own: Callable) -> void:
	if own.is_valid():
		own.call(world, pos)
	if Blocks.dry_table[world.get_block(pos)] < 0:
		return
	var below := pos + Vector3i.DOWN
	if _can_flow_into(world, below):
		_flow_into(world, below, "water", 8)
		return
	for offset in _flow_directions(world, pos, "water"):
		if _can_flow_into(world, pos + offset):
			_flow_into(world, pos + offset, "water", SETTINGS.water.step)


## Lava sets things on fire like the classic game: on a random tick it
## tries a few cells above it; air next to something that burns catches fire.
## Ice melts into water like the classic game where block light is
## brighter than 8 (a torch within about 5 blocks, lava or fire next to it),
## and now and then (1 in 6 random ticks) outside the cold biomes.
static func ice_random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	# (the climate is looked up only for the 1 tick in 6 that could melt it:
	# it was most of an ice block's tick, and frozen lakes have thousands)
	if world.get_block_light(pos) > 8 or (world.rng.randi_range(0, 5) == 0 and not Weather.snows_at(world, pos.x, pos.z)):
		world.set_block(pos, Blocks.id_of("water"))


static func lava_random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	var cell := pos
	for i in world.rng.randi_range(0, 2):
		cell += Vector3i(world.rng.randi_range(-1, 1), 1, world.rng.randi_range(-1, 1))
		var id := world.get_block(cell)
		if id == Blocks.AIR:
			if FireBehavior._spread_chance(world, cell) > 0:
				FireBehavior.ignite(world, cell)
				return
		elif Blocks.collides_table[id] == 1:
			return


## Lava surfaces pop (a spark and a blip, 1 in 100) and bubble (1 in 200),
## like the classic game, and now and then (1 in 12) throw tiny embers.
static func lava_display_tick(world: VoxelWorld, pos: Vector3i, rng: RandomNumberGenerator) -> void:
	if world.get_block(pos + Vector3i.UP) != Blocks.AIR:
		return
	var surface := Vector3(pos) + Vector3(rng.randf(), 1.0, rng.randf())
	if rng.randi_range(0, 99) == 0:
		world.particles.lava_pop(surface)
		Sounds.play("liquid/lavapop", surface, 0.2 + rng.randf() * 0.2, 0.9 + rng.randf() * 0.15)
	if rng.randi_range(0, 199) == 0:
		Sounds.play("liquid/lava", surface, 0.2 + rng.randf() * 0.2, 0.9 + rng.randf() * 0.15)
	# Bubbling: now and then a tiny ember or two jumps out of the surface.
	if rng.randi_range(0, 11) == 0:
		world.particles.embers(surface, 1 + rng.randi_range(0, 1))


## Flowing water babbles now and then (1 in 64), like the classic game.
static func water_display_tick(world: VoxelWorld, pos: Vector3i, rng: RandomNumberGenerator) -> void:
	var level := Blocks.liquid_level_table[world.get_block(pos)]
	if level > 0 and level < 8 and rng.randi_range(0, 63) == 0:
		Sounds.play("liquid/water", Vector3(pos) + Vector3(0.5, 0.5, 0.5), rng.randf() * 0.25 + 0.75, rng.randf() + 0.5)


## Lava touching water (above or beside) hardens. Returns true if it did.
static func _harden(world: VoxelWorld, pos: Vector3i) -> bool:
	for offset: Vector3i in [Vector3i.UP, Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		if level_at(world, pos + offset, "water") >= 0:
			var level := Blocks.liquid_level_table[world.get_block(pos)]
			world.particles.hiss(Vector3(pos) + Vector3(0.5, 1.0, 0.5))
			Sounds.play("random/fizz", Vector3(pos) + Vector3(0.5, 0.5, 0.5), 0.5, randf_range(2.6, 3.4) / 1.5)
			world.set_block(pos, Blocks.id_of("obsidian" if level == 0 else "cobblestone"))
			return true
	return false


static func _flow_into(world: VoxelWorld, pos: Vector3i, family: String, level: int) -> void:
	var there := world.get_block(pos)
	if there != Blocks.AIR:
		# A plant or a torch in the way: water washes it away, lava burns it.
		world.destroy_block(pos, family == "water", true, false)
	world.set_block(pos, liquid_id(family, level))


## Whether a liquid flowing in washes this block away (plants, torches...).
static func washable(id: int) -> bool:
	if _washable.is_empty():
		_washable.resize(Blocks.count())
		for i in Blocks.count():
			var family := Blocks.family_of(i)
			var washed := Blocks.replaceable_table[i] == 1 or family in WASHED_FAMILIES or family.ends_with("torch")
			_washable[i] = 1 if washed and not family in KEPT_FAMILIES else 0
	return _washable[id] == 1


## Air or something washable in a loaded chunk: liquid can move in.
static func _can_flow_into(world: VoxelWorld, pos: Vector3i) -> bool:
	if pos.y < 0 or pos.y >= world.height or not world.is_inside(pos):
		return false
	var id := world.get_block(pos)
	return id == Blocks.AIR or washable(id)


## Anything but air, washable blocks and the same liquid stops it (unloaded
## chunks too).
static func _blocks_flow(world: VoxelWorld, pos: Vector3i, family: String) -> bool:
	if pos.y < 0 or pos.y >= world.height or not world.is_inside(pos):
		return true
	var id := world.get_block(pos)
	if id == Blocks.AIR or washable(id):
		return false
	return level_at(world, pos, family) < 0


## Directions to spread to: toward the nearest drop within SEARCH_DEPTH
## blocks (all equally near ones), or every open direction.
static func _flow_directions(world: VoxelWorld, pos: Vector3i, family: String) -> Array[Vector3i]:
	var costs: Array[int] = []
	var best := 1000
	for offset in HORIZONTAL:
		var next := pos + offset
		var cost := 1000
		if not _blocks_flow(world, next, family) and level_at(world, next, family) != 0:
			if not _blocks_flow(world, next + Vector3i.DOWN, family):
				cost = 0
			else:
				cost = _flow_cost(world, next, 1, -offset, family)
		costs.append(cost)
		best = mini(best, cost)
	var result: Array[Vector3i] = []
	for k in HORIZONTAL.size():
		if costs[k] == best:
			result.append(HORIZONTAL[k])
	return result


static func _flow_cost(world: VoxelWorld, pos: Vector3i, depth: int, came_from: Vector3i, family: String) -> int:
	var best := 1000
	for offset in HORIZONTAL:
		if offset == came_from:
			continue
		var next := pos + offset
		if _blocks_flow(world, next, family) or level_at(world, next, family) == 0:
			continue
		if not _blocks_flow(world, next + Vector3i.DOWN, family):
			return depth
		if depth < SEARCH_DEPTH:
			best = mini(best, _flow_cost(world, next, depth + 1, -offset, family))
	return best


## The height of the liquid's surface in its block (world y), like the
## game's: a source 8/9 high, each flowing level 1/9 lower, full when the
## same liquid is above.
static func surface_height(world: VoxelWorld, pos: Vector3i) -> float:
	var id := world.get_block(pos)
	if Blocks.liquid_table[id] == 0:
		return float(pos.y)
	var above := world.get_block(pos + Vector3i.UP)
	if Blocks.liquid_table[above] == 1 and Blocks.family_of(above) == Blocks.family_of(id):
		return pos.y + 1.0
	var level := Blocks.liquid_level_table[id]
	var share := 0.0 if level >= 8 else (level + 1) / 9.0
	return pos.y + 1.0 - share


## Direction of the current at a liquid block, like the classic game:
## toward lower neighbors (and down along a falling column next to walls).
## Not normalized; ZERO in still liquid.
static func flow_vector(world: VoxelWorld, pos: Vector3i) -> Vector3:
	var id := world.get_block(pos)
	if Blocks.liquid_table[id] == 0:
		return Vector3.ZERO
	var family := Blocks.family_of(id)
	var level := Blocks.liquid_level_table[id]
	var own := 0 if level >= 8 else level
	var flow := Vector3.ZERO
	for offset in HORIZONTAL:
		var other := level_at(world, pos + offset, family)
		if other < 0:
			if not _blocks_flow(world, pos + offset, family):
				# Open side: toward the liquid that falls below it.
				var below := level_at(world, pos + offset + Vector3i.DOWN, family)
				if below >= 0:
					var effective := 0 if below >= 8 else below
					flow += Vector3(offset) * (effective - (own - 8))
		else:
			var effective := 0 if other >= 8 else other
			flow += Vector3(offset) * (effective - own)
	if level >= 8:
		for offset in HORIZONTAL:
			if _blocks_flow(world, pos + offset, family) or _blocks_flow(world, pos + offset + Vector3i.UP, family):
				flow = flow.normalized() + Vector3(0, -6, 0)
				break
	return flow
