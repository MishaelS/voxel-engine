class_name MossBehavior
extends RefCounted
## Cobblestone under a grass block: the grass's roots grow into it and, over
## time (a random tick, 1 in CHANCE), it turns into mossy cobblestone
## (on average about 9 minutes at the default random tick speed).

const CHANCE := 8

static var _grass := PackedByteArray() # block id -> 1 for grass blocks
static var _mossy := -1


static func random_tick(world: VoxelWorld, pos: Vector3i) -> void:
	if _grass.is_empty():
		var grass_tick := Callable(GrassBehavior, "random_tick")
		for block in Blocks.types:
			_grass.append(1 if block.random_tick == grass_tick else 0)
		_mossy = Blocks.id_of("mossy_cobblestone")
	if _grass[world.get_block(pos + Vector3i.UP)] == 0 or world.rng.randi_range(1, CHANCE) != 1:
		return
	world.set_block(pos, _mossy)
