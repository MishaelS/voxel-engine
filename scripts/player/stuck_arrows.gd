class_name StuckArrows
extends RefCounted
## Arrows stuck in a player, like the modern game's: each one that hits
## stays in the body (Player.stuck_arrows) and is drawn sticking out of a
## random part of it - the body mostly, the arms, legs or head now and then
## - at a random slant, its tip and a good part of the shaft inside. They
## fall out one by one after a while (Player) and are gone on death. Seen in
## the third-person view (PlayerModel) and on the other players of a
## network game (RemotePlayer: their number comes with the gear).

## Most drawn at once.
const MOST := 12
## How much of an arrow's real size (0.9 blocks) is drawn.
const SIZE := 0.6
## The parts they stick in, by weight.
const PARTS := {"body": 5, "right_arm": 2, "left_arm": 2, "right_leg": 1, "left_leg": 1, "head": 1}


## Makes the drawn arrows match `count` in a model built by MobModels
## ("player"): `shown` = the arrow nodes drawn now (changed in place).
## `seed`: the same arrows stay in the same places as more come.
static func show(model: Dictionary, count: int, shown: Array, seed: int) -> void:
	count = clampi(count, 0, MOST)
	while shown.size() > count:
		var node: Node3D = shown.pop_back()
		if is_instance_valid(node):
			node.queue_free()
	if shown.size() == count:
		return
	var parts: Dictionary = model.parts
	var spec_parts := {}
	for part: Dictionary in model.spec.parts:
		spec_parts[part.name] = part
	var scale: float = (model.root as Node3D).scale.x
	while shown.size() < count:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed, shown.size()])
		var part_name := _pick(rng)
		var part: Dictionary = spec_parts.get(part_name, {})
		var pivot: Node3D = parts.get(part_name)
		if part.is_empty() or pivot == null:
			shown.append(null)
			continue
		# A point inside the part's box (model pixels, from its pivot).
		var from := Vector3(part.from[0], part.from[1], part.from[2]) - Vector3(part.pivot[0], part.pivot[1], part.pivot[2])
		var size := Vector3(part.size[0], part.size[1], part.size[2])
		var inside := from + Vector3(rng.randf_range(0.2, 0.8) * size.x, rng.randf_range(0.15, 0.85) * size.y,
			rng.randf_range(0.2, 0.8) * size.z)
		# Coming in from a random side (its tip along +Z pointing in).
		var direction := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1))
		if direction.length_squared() < 0.01:
			direction = Vector3.BACK
		var arrow := MeshInstance3D.new()
		arrow.mesh = Arrow._arrow_mesh()
		arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var basis := Basis.looking_at(-direction.normalized(), Vector3.UP if absf(direction.normalized().y) < 0.95 else Vector3.RIGHT)
		# (the mesh is in blocks, the model in pixels times `scale`)
		arrow.transform = Transform3D(basis.scaled(Vector3.ONE * SIZE / scale), inside - basis * Vector3(0, 0, 0.12) / scale)
		pivot.add_child(arrow)
		shown.append(arrow)


static func _pick(rng: RandomNumberGenerator) -> String:
	var total := 0
	for name: String in PARTS:
		total += int(PARTS[name])
	var roll := rng.randi_range(0, total - 1)
	for name: String in PARTS:
		roll -= int(PARTS[name])
		if roll < 0:
			return name
	return "body"
