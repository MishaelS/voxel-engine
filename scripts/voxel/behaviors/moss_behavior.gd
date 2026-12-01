class_name MossBehavior
extends RefCounted
## Cobblestone under a grass block: the grass's roots grow into it and, in
## a long rain only (Weather.long_rain: raining LONG_RAIN ticks without a
## break, 5 minutes), it may turn into mossy cobblestone (a random tick, 1 in
## CHANCE): at the default random tick speed after about five long rains.

const CHANCE := 16

static var _grass := PackedByteArray() # block id -> 1 for grass blocks
static var _mossy := -1


static func random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	if _grass.is_empty():
		var grass_tick := Callable(GrassBehavior, "random_tick")
		for block in Blocks.types:
			_grass.append(1 if block.random_tick == grass_tick else 0)
		_mossy = Blocks.id_of("mossy_cobblestone")
	if world.weather == null or not world.weather.long_rain():
		return
	if _grass[world.get_block(pos + Vector3i.UP)] == 0 or world.rng.randi_range(1, CHANCE) != 1:
		return
	world.set_block(pos, _mossy)
