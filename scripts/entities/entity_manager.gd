class_name EntityManager
extends Node3D
## Keeps the world's entities (Entity): adds and removes them, ticks them
## every game tick (TickLoop, Phase.ENTITIES) while the ground under them is
## loaded, and saves / loads them with the world.
## Entity types are registered by name in TYPES (the save keeps the name).
##
## Only the entities of loaded columns are here as nodes. One whose column
## is not loaded waits as its saved state (`_parked`, by column) and comes
## back when the column loads: a world played for long has creatures all
## over it, and every one of them cost a node, a turn in every tick and a
## frame's _process wherever the player was. Those in loaded columns out of
## the simulated area stand still and take no frame time (Entity.doze).

## Type name -> script. Add new entity types here.
const TYPES := {
	"entity": preload("res://scripts/entities/entity.gd"),
}

var world: VoxelWorld
var _entities: Array[Entity] = []
## Column -> the saved states of the entities waiting there for it to load.
var _parked := {}
## States whose column has loaded, made into entities a few a frame.
var _waking: Array[Dictionary] = []
const WAKES_PER_FRAME := 3
## Natural mob spawning around the player.
var spawner: MobSpawner


func _ready() -> void:
	TickLoop.add_listener(_tick, TickLoop.Phase.ENTITIES)
	# Every creature's model made once now, while the world loads (its
	# meshes and textures are kept): the first of a kind to spawn stalled
	# a tick building them.
	for type: String in Mob.TYPES:
		MobModels.build(type).root.free()


func _exit_tree() -> void:
	TickLoop.remove_listener(_tick)


func count() -> int:
	return _entities.size()


func all() -> Array[Entity]:
	return _entities


## Adds an entity at `position` (feet). On a network client the host makes
## the world's entities: one made here (an arrow shot, a boat put down) is
## sent to the host (Net.send_spawn, with its state and speed set just
## after) and goes; the host's copy comes back in its snapshots.
func spawn(entity: Entity, position: Vector3) -> Entity:
	entity.world = world
	add_child(entity)
	entity.teleport(position)
	_entities.append(entity)
	if world and world.remote and not entity.puppet and entity.type_name() != "fishing_bobber": # (each player's own)
		_hand_to_host.call_deferred(entity)
	return entity


func _hand_to_host(entity: Entity) -> void:
	if not is_instance_valid(entity) or entity.removed:
		return
	Net.send_spawn(entity)
	entity.removed = true


## A client: the entity with the host's number, or null.
func by_net_id(id: int) -> Entity:
	for entity in _entities:
		if entity.net_id == id and not entity.removed:
			return entity
	return null


## A new entity of a registered type (mobs by their name), or null.
func create(type: String) -> Entity:
	if Mob.TYPES.has(type):
		return Mob.create(type)
	if type == "arrow":
		return Arrow.new()
	if type == "snowball" or type == "egg":
		return ThrownItem.create(type)
	if type == "painting":
		return Painting.new()
	if type == "tnt":
		return PrimedTnt.new()
	if type in ["minecart", "chest_minecart", "furnace_minecart"]:
		return Minecart.create(type)
	if type == "boat":
		return Boat.new()
	var script: Script = TYPES.get(type)
	return script.new() if script else null


## The entity hit first by a ray (its box), within `max_distance`:
## [entity, distance], or [] when none.
func raycast(origin: Vector3, direction: Vector3, max_distance: float, ignore: Entity = null) -> Array:
	var best: Entity = null
	var best_distance := max_distance
	var to := origin + direction.normalized() * max_distance
	for entity in _entities:
		if entity == ignore or entity.is_dead() or entity.removed or not entity.can_be_hit():
			continue
		var box := entity.hit_box().grow(0.1)
		var hit: Variant = box.intersects_segment(origin, to)
		if hit != null:
			var distance := origin.distance_to(hit)
			if distance < best_distance:
				best_distance = distance
				best = entity
	return [best, best_distance] if best else []


## Mobs of a type within `radius` of a point.
func count_near(type: String, point: Vector3, radius: float) -> int:
	var total := 0
	for entity in _entities:
		if entity.type_name() == type and entity.feet().distance_to(point) <= radius:
			total += 1
	return total


## Entities whose middle is within `radius` of `point`.
func near(point: Vector3, radius: float) -> Array[Entity]:
	var result: Array[Entity] = []
	for entity in _entities:
		if not entity.is_dead() and entity.center().distance_squared_to(point) <= radius * radius:
			result.append(entity)
	return result


func clear() -> void:
	for entity in _entities:
		entity.queue_free()
	_entities.clear()
	_parked.clear()
	_waking.clear()


# --- Entities of columns not loaded ------------------------------------------------

static func column_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x) >> 4, floori(position.z) >> 4)


func parked_count() -> int:
	var total := _waking.size()
	for states: Array in _parked.values():
		total += states.size()
	return total


func _park_state(state: Dictionary) -> void:
	var column := column_of(state.get("position", Vector3.ZERO))
	if not _parked.has(column):
		_parked[column] = []
	(_parked[column] as Array).append(state)


## An entity whose column is not loaded (it walked out, or the column went
## behind the player) is put away as its saved state. One riding a creature
## goes with it (a spider jockey's skeleton is in the spider's state); what
## a player rides stays (it may run ahead of the columns being made).
func _park(entity: Entity) -> void:
	if entity.is_dead() or entity.type_name() == "fishing_bobber":
		return
	var player := world.player as Player
	if (player and player.vehicle == entity) or entity.remote_rider != 0:
		return
	if entity.vehicle is Mob and is_instance_valid(entity.vehicle) and not entity.vehicle.removed:
		return
	_park_state(entity.save_state())
	if entity is Mob and entity.rider is Mob and is_instance_valid(entity.rider) and entity.rider.vehicle == entity:
		entity.rider.removed = true
	entity.removed = true


## VoxelWorld: a column has loaded; what waited there comes back.
func column_loaded(column: Vector2i) -> void:
	if _parked.has(column):
		_waking.append_array(_parked[column])
		_parked.erase(column)


func _process(_delta: float) -> void:
	var made := 0
	while made < WAKES_PER_FRAME and not _waking.is_empty():
		var state: Dictionary = _waking.pop_back()
		if not world.is_column_loaded(column_of(state.get("position", Vector3.ZERO))):
			_park_state(state) # (gone again before its turn)
			continue
		var entity := create(state.get("type", ""))
		if entity:
			spawn(entity, state.get("position", Vector3.ZERO))
			entity.load_state(state)
			made += 1


## Time of the last tick by entity type, and "spawner" (microseconds), for
## profiling.
var tick_times := {}


## Creatures far and idle, and those out of the simulated area, are seen
## to once in this many ticks.
const REST_EVERY := 20


func _tick(tick_index: int) -> void:
	tick_times.clear()
	var started := Time.get_ticks_usec()
	if spawner == null and world and not world.remote: # (a client's creatures come from the host: next step)
		spawner = MobSpawner.new(world)
	if spawner:
		spawner.tick()
	tick_times["spawner"] = Time.get_ticks_usec() - started
	var players := world.player_positions(false)
	var carts: Array[Minecart] = []
	var near: Array[Mob] = [] # the creatures of the simulated area (_push_apart)
	var i := 0
	while i < _entities.size():
		var entity := _entities[i]
		if entity is Minecart and not entity.puppet and not entity.removed:
			carts.append(entity)
		# (spread over the ticks: each its own turn of every REST_EVERY)
		var turn := (tick_index + entity.get_instance_id()) % REST_EVERY == 0
		if entity.puppet and not entity.removed:
			entity.puppet_tick() # (a client: the host's snapshots move it)
		elif not entity.removed and world.is_inside(Vector3i(entity.feet().floor())):
			if not world.is_simulated(entity.feet()):
				# Out of the simulated area: waits as it is (the modern
				# game's simulation distance), with nothing to do in a frame.
				if not entity.dozing:
					entity.rest()
					entity.doze(true)
				if turn and entity is Mob:
					(entity as Mob).sleep_tick()
			else:
				if entity.dozing:
					entity.doze(false)
				if entity is Mob:
					near.append(entity)
				if entity is Mob and not turn and (entity as Mob).can_rest(players):
					entity.rest() # far and idle: ticked only now and then (Mob.can_rest)
				else:
					var before := Time.get_ticks_usec()
					entity.tick()
					var kind := entity.type_name()
					tick_times[kind] = tick_times.get(kind, 0) + Time.get_ticks_usec() - before
		elif not entity.removed and not entity.puppet and not world.remote \
				and not world.is_column_loaded(column_of(entity.feet())):
			_park(entity)
		if entity.removed:
			entity.queue_free()
			_entities.remove_at(i)
			continue
		i += 1
	if carts.size() > 1:
		Minecart.push_carts(carts)
	var t := Time.get_ticks_usec()
	_push_apart(near)
	tick_times["push"] = Time.get_ticks_usec() - t


## Creatures push each other apart like Beta's (Entity.applyEntityCollision):
## two whose boxes overlap get 0.05 a tick away from each other (less the
## farther apart they already are), so a crowd spreads out instead of
## standing in one spot and holding itself up. Neighbors are found by
## 2-block cells. `near`: the creatures of the simulated area (the rest
## stand still).
func _push_apart(near: Array[Mob]) -> void:
	var cells := {}
	var mobs: Array[Mob] = []
	for mob in near:
		if not mob.removed and not mob.puppet and not mob.is_dead() \
				and mob.vehicle == null and mob.rider == null:
			var cell := Vector2i(floori(mob._x) >> 1, floori(mob._z) >> 1)
			if not cells.has(cell):
				cells[cell] = []
			(cells[cell] as Array).append(mobs.size())
			mobs.append(mob)
	for a in mobs.size():
		var mob := mobs[a]
		var cell := Vector2i(floori(mob._x) >> 1, floori(mob._z) >> 1)
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var close: Variant = cells.get(cell + Vector2i(dx, dz))
				if close == null:
					continue
				for b: int in close:
					if b <= a:
						continue # (each pair once)
					var other := mobs[b]
					var reach := mob.half_width + other.half_width
					var x := other._x - mob._x
					var z := other._z - mob._z
					if absf(x) >= reach or absf(z) >= reach or absf(other._y - mob._y) >= maxf(mob.height, other.height):
						continue
					var d := maxf(absf(x), absf(z))
					if d < 0.01:
						x = randf_range(-0.01, 0.01) # (right on top of each other: any way)
						z = randf_range(-0.01, 0.01)
						d = 0.01
					var strength := minf(1.0 / sqrt(d), 1.0) * 0.05 / sqrt(d)
					mob.velocity.x -= x * strength
					mob.velocity.z -= z * strength
					other.velocity.x += x * strength
					other.velocity.z += z * strength


func save_state() -> Array:
	var result := []
	for entity in _entities:
		if not entity.is_dead() and not entity.removed:
			if entity.vehicle is Mob and is_instance_valid(entity.vehicle) and not entity.vehicle.removed:
				continue # (a spider jockey's skeleton: saved with its spider, Mob.save_state)
			result.append(entity.save_state())
	for states: Array in _parked.values():
		result.append_array(states)
	result.append_array(_waking)
	return result


## Every saved entity waits for its column to load (column_loaded).
func load_state(saved: Array) -> void:
	for state: Variant in saved:
		if state is Dictionary:
			if world.is_column_loaded(column_of(state.get("position", Vector3.ZERO))):
				_waking.append(state)
			else:
				_park_state(state)
