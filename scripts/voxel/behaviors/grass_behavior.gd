class_name GrassBehavior
extends RefCounted
## Grass blocks on a random tick, like the classic game:
## - under water (any liquid above) or under a block that lets little light
##   through with almost no light (< 4) above -> turns into dirt; an opaque
##   block on top always kills it;
## - with enough light above (9+) it spreads onto dirt nearby (x/z +-1,
##   y -3..+1) that is not covered and not under water, keeping its own
##   biome tint.

const SPREAD_ATTEMPTS := 4
const SPREAD_LIGHT := 9
const SURVIVE_LIGHT := 4

static var _dirt := -1


static func random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	if _dirt < 0:
		_dirt = Blocks.id_of("dirt")
	var grass := world.get_block(pos)
	if not can_live(world, pos):
		world.set_block(pos, _dirt)
		return
	if world.get_light(pos + Vector3i.UP) < SPREAD_LIGHT:
		return
	for i in SPREAD_ATTEMPTS:
		var target := pos + Vector3i(world.rng.randi_range(-1, 1), world.rng.randi_range(-3, 1), world.rng.randi_range(-1, 1))
		if world.get_block(target) == _dirt and can_live(world, target):
			world.set_block(target, grass)


## Dirt slabs and grass slabs (Blocks: "dirt_slab", "grass_slab"):
## - a grass slab dies back to a dirt slab like grass to dirt, and spreads
##   like grass, onto dirt and dirt slabs;
## - a lower dirt slab with grass near it (where grass would reach it:
##   x / z +-1, y -1..+3) and enough light grows over with grass by itself
##   on its random tick (grass's own ticks skip spots with no plain dirt
##   near: NativePath.random_ticks_pruned).
static var _dirt_slab := -1
static var _grass_slab := -1


static func _slabs() -> void:
	if _dirt_slab < 0:
		_dirt_slab = Blocks.id_of("dirt_slab")
		_grass_slab = Blocks.id_of("grass_slab")
		_dirt = Blocks.id_of("dirt")


static func slab_random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	_slabs()
	if not can_live(world, pos):
		world.set_block(pos, _dirt_slab)
		return
	if world.get_light(pos + Vector3i.UP) < SPREAD_LIGHT:
		return
	for i in SPREAD_ATTEMPTS:
		var target := pos + Vector3i(world.rng.randi_range(-1, 1), world.rng.randi_range(-3, 1), world.rng.randi_range(-1, 1))
		var there := world.get_block(target)
		if (there == _dirt or there == _dirt_slab) and can_live(world, target):
			world.set_block(target, Blocks.id_of("grass_plains") if there == _dirt else _grass_slab)


static func dirt_slab_tick(world: VoxelWorld, pos: Vector3i) -> void:
	_slabs()
	if not can_live(world, pos) or world.get_light(pos + Vector3i.UP) < SPREAD_LIGHT:
		return
	for dy in range(-1, 4):
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var id := world.get_block(pos + Vector3i(dx, dy, dz))
				if id == _grass_slab or Blocks.get_type(id).random_tick == Callable(GrassBehavior, "random_tick"):
					if world.rng.randi_range(0, 3) == 0: # (about as fast as grass spreads onto dirt)
						world.set_block(pos, _grass_slab)
					return


## Grass can stay on the block at `pos`: nothing opaque or liquid on top
## (nor water in a block there), and some light comes in.
static func can_live(world: VoxelWorld, pos: Vector3i) -> bool:
	var above := world.get_block(pos + Vector3i.UP)
	if Blocks.is_opaque(above) or Blocks.liquid_table[above] == 1 or Blocks.water_table[above] == 1:
		return false
	return Blocks.light_opacity_table[above] <= 2 or world.get_light(pos + Vector3i.UP) >= SURVIVE_LIGHT
