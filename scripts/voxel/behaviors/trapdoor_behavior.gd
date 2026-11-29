class_name TrapdoorBehavior
extends RefCounted
## Trapdoors: hinged on one side of the cell, in its lower half (Beta's) or,
## like the modern game, in the upper half ("trapdoor_top": against the
## upper half of a wall or under a ceiling); on a floor, under a ceiling
## or on a wall, and like the modern game's nothing has to hold them. Open,
## either one stands up along its hinge side; closed again it goes back to
## its half.

const FAMILIES: Array[String] = ["trapdoor", "trapdoor_open", "trapdoor_top", "trapdoor_top_open"]


## Nothing has to hold a trapdoor (the modern game's): no update of its own
## (Redstone opens it when powered).
static func on_update(_world: VoxelWorld, _pos: Vector3i) -> void:
	pass


static func is_trapdoor(family: String) -> bool:
	return family in FAMILIES


static func is_open(family: String) -> bool:
	return family.ends_with("_open")


## The same trapdoor (half and facing) opened or closed.
static func with_open(id: int, open: bool) -> int:
	var family := Blocks.family_of(id)
	var base := "trapdoor_top" if family.begins_with("trapdoor_top") else "trapdoor"
	return Blocks.variant(base + "_open" if open else base, Blocks.facing_table[id])


## Opens a closed trapdoor, closes an open one, with the door's sound.
static func toggle(world: VoxelWorld, pos: Vector3i) -> void:
	var id := world.get_block(pos)
	var open := not is_open(Blocks.family_of(id))
	world.set_block(pos, with_open(id, open))
	Sounds.play("door/" + ("open" if open else "close"), Vector3(pos) + Vector3(0.5, 0.5, 0.5), 1.0, randf() * 0.1 + 0.9)
