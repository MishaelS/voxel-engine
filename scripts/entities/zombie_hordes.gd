class_name ZombieHordes
extends RefCounted
## Zombie hordes (MobSpawner ticks them, on the host):
## - about ten zombies close together (HORDE_MIN within GATHER blocks of one
##   of them) gather into a horde, led by one of them (the leader; the next
##   when it falls); fewer than HORDE_KEEP left, it falls apart;
## - a horde shares what it knows: the player one of them sees is the whole
##   horde's, and the horde smells a player it went after within its
##   SMELL range even out of sight (no more giving up round a corner);
## - its level (1..MAX_LEVEL) grows with its size and the time it has been
##   together (and comes higher in a horde that came for a player who has
##   lived long): only the leader looks for the way (longer ways round, the
##   higher the level: Pathfinder's HORDE_BUDGET, apart from the other
##   creatures'), the others take up its path from the point of it nearest
##   to them and follow it (one search for the whole horde); the horde
##   follows farther;
## - at night a horde can come for a player (a try every EVENT_TICKS): more
##   often and bigger on harder difficulties and the more days the player
##   has lived without dying (Player.alive_ticks).

const GATHER := 10.0
const HORDE_MIN := 10
const HORDE_KEEP := 4
const HORDE_MAX := 24
const MAX_LEVEL := 5
## Ticks together for each level more.
const LEVEL_TICKS := 1200
## A player one of them saw this many ticks ago at most is the horde's.
const SEEN_LATELY := 40
const SMELL := 16.0
const SMELL_PER_LEVEL := 6.0
## Path search cells for its zombies: CHASE_NODES and this much more a level.
const NODES_PER_LEVEL := 600
## Night hordes: a try every EVENT_TICKS per player, its chance by difficulty
## (none on Peaceful), times 1 + DAY_FACTOR a day lived, at most EVENT_MOST;
## never two within EVENT_GAP ticks for a player.
const EVENT_TICKS := 600
const EVENT_CHANCE := [0.0, 0.02, 0.04, 0.07]
const DAY_FACTOR := 0.3
const EVENT_MOST := 0.4
const EVENT_GAP := 6000
## Its size: by difficulty, plus one every SIZE_DAYS days lived, at most HORDE_MAX.
const EVENT_SIZE := [0, 10, 11, 12]
const SIZE_DAYS := 2
const EVENT_DISTANCE := Vector2(24.0, 36.0)


class Horde:
	var members: Array[Mob] = []
	var leader: Mob
	## The leader's latest path, for the others (`version`: which one).
	var path: Array[Vector3i] = []
	var version := 0
	var target: Node3D
	var last_seen := Vector3.INF
	var age := 0
	## Level the horde starts at (a night horde for a player who lived long).
	var bonus := 0
	var level := 1

	func center() -> Vector3:
		var sum := Vector3.ZERO
		for m in members:
			sum += m.feet()
		return sum / maxf(members.size(), 1)

	## Cells the leader's path search may look at.
	func path_nodes() -> int:
		return Mob.CHASE_NODES + NODES_PER_LEVEL * level

	## How far the horde follows its player.
	func chase_range() -> float:
		return Mob.CHASE_RANGE + 8.0 * level

	func smell() -> float:
		return SMELL + SMELL_PER_LEVEL * level


var world: VoxelWorld
var hordes: Array[Horde] = []
var _counter := 0
var _last_event := {} # player -> game tick of its last night horde


func _init(owner: VoxelWorld) -> void:
	world = owner


## How many whole days a player has lived without dying (others: the
## world's days).
func days_alive(who) -> int:
	if who is Player:
		return (who as Player).alive_ticks / WorldClock.TICKS_PER_DAY
	return world.clock.day()


func tick(players: Array, spawning: bool = true) -> void:
	_counter += 1
	if _counter % 10 == 0:
		_update(players)
	if spawning and _counter % EVENT_TICKS == 0:
		for who in players:
			_night_event(who)


func _update(players: Array) -> void:
	# The ones gone leave; a horde of one is none.
	for horde in hordes.duplicate():
		var alive: Array[Mob] = []
		for m in horde.members:
			if is_instance_valid(m) and not m.removed and not m.is_dead():
				alive.append(m)
		horde.members = alive
		if horde.members.size() < HORDE_KEEP:
			for m in horde.members:
				m.horde = null
			hordes.erase(horde)
			continue
		if not is_instance_valid(horde.leader) or not horde.members.has(horde.leader): # (a leader gone: freed)
			horde.leader = horde.members[0]
			horde.path.clear()
	# Gathering: zombies near the players, close together.
	var zombies: Array[Mob] = []
	var seen := {}
	for at in players:
		for entity in world.entities.near((at as Node3D).global_position, 96.0):
			if entity is Mob and (entity as Mob).mob_type == "zombie" and not entity.removed \
					and not (entity as Mob).is_dead() and not seen.has(entity):
				seen[entity] = true
				zombies.append(entity)
	for zombie in zombies:
		if zombie.horde != null:
			continue
		var near: Array[Mob] = []
		var joined: Horde = null
		for other in zombies:
			if other != zombie and other.feet().distance_to(zombie.feet()) < GATHER:
				near.append(other)
				if other.horde != null and joined == null and other.horde.members.size() < HORDE_MAX:
					joined = other.horde
		if joined != null:
			_join(joined, zombie)
		elif near.size() + 1 >= HORDE_MIN:
			var horde := Horde.new()
			hordes.append(horde)
			_join(horde, zombie)
			for other in near:
				if other.horde == null and horde.members.size() < HORDE_MAX:
					_join(horde, other)
	for horde in hordes:
		_think(horde, players)


func _join(horde: Horde, zombie: Mob) -> void:
	horde.members.append(zombie)
	zombie.horde = horde
	if horde.leader == null:
		horde.leader = zombie


## What the horde knows and passes on: its player (one of them sees it, or
## it smells it), where it is; its level.
func _think(horde: Horde, players: Array) -> void:
	horde.age += 10
	horde.level = clampi(1 + horde.bonus + (horde.members.size() - HORDE_MIN) / 3 + horde.age / LEVEL_TICKS, 1, MAX_LEVEL)
	var target: Node3D = horde.target
	if target != null and (not is_instance_valid(target) or bool(target.get("dead")) or target.is_creative()):
		target = null
	# One of them sees a player (or saw it a moment ago): the horde's.
	for m in horde.members:
		if m.target != null and m.target in players and m._unseen < SEEN_LATELY:
			target = m.target
			horde.last_seen = m._last_seen if m._unseen > 0 and m._last_seen != Vector3.INF else target.global_position
			break
	if target != null:
		var middle := horde.center()
		var distance := target.global_position.distance_to(middle)
		if distance > horde.chase_range() + 16.0:
			target = null # (gone far away)
		elif distance < horde.smell():
			horde.last_seen = target.global_position # smelled
	horde.target = target
	if target == null:
		horde.last_seen = Vector3.INF
		return
	for m in horde.members:
		if m.target == null or m.target == target:
			m.target = target
			if horde.last_seen != Vector3.INF and m._unseen > 0:
				m._last_seen = horde.last_seen
				m._unseen = mini(m._unseen, 1) # (the horde knows: no giving up)


## A night horde may come for `who`: zombies gathering in the dark out of
## sight (EVENT_DISTANCE away), already a horde after it.
func _night_event(who) -> void:
	var difficulty: int = clampi(Settings.get_value("difficulty"), 0, 3)
	if difficulty == 0 or who == null or bool(who.get("dead")) or who.is_creative():
		return
	var time := world.clock.time_of_day()
	if time < 13000.0 or time > 22500.0:
		return
	if world.clock.game_time - int(_last_event.get(who, -EVENT_GAP)) < EVENT_GAP:
		return
	if world.save and "zombie" in world.save.no_spawn:
		return
	var days := days_alive(who)
	var chance: float = minf(EVENT_CHANCE[difficulty] * (1.0 + DAY_FACTOR * days), EVENT_MOST)
	if randf() >= chance:
		return
	var at: Vector3 = (who as Node3D).global_position
	var size: int = mini(EVENT_SIZE[difficulty] + days / SIZE_DAYS, HORDE_MAX)
	var horde := Horde.new()
	horde.bonus = mini(days / 3, MAX_LEVEL - 1)
	var chosen := Vector3i.MAX # (the place they gather: all from one side)
	for attempt in 12:
		var spot := chosen
		if chosen == Vector3i.MAX:
			var angle := randf() * TAU
			var distance := randf_range(EVENT_DISTANCE.x, EVENT_DISTANCE.y)
			var x := floori(at.x + cos(angle) * distance)
			var z := floori(at.z + sin(angle) * distance)
			spot = Vector3i(x, world.surface_height(x, z) + 1, z)
			if absi(spot.y - floori(at.y)) > 12 or not world.is_inside(spot):
				continue
		for i in size * 3:
			if horde.members.size() >= size:
				break
			var cell := spot + Vector3i(randi_range(-4, 4), 0, randi_range(-4, 4))
			cell.y = world.surface_height(cell.x, cell.z) + 1
			if absi(cell.y - spot.y) > 3 or not world.entities.spawner._suits("monster", "zombie", cell):
				continue
			var zombie := Mob.create("zombie")
			zombie.equip()
			world.entities.spawn(zombie, Vector3(cell) + Vector3(0.5, 0.0, 0.5))
			_join(horde, zombie)
		if not horde.members.is_empty():
			chosen = spot
		if horde.members.size() >= size:
			break
	if horde.members.size() < HORDE_MIN:
		for m in horde.members:
			m.horde = null # (too few found room: a few zombies, no horde)
		return
	_last_event[who] = world.clock.game_time
	horde.target = who
	horde.last_seen = at
	hordes.append(horde)
	for m in horde.members:
		m.target = who
		m._last_seen = at
		m._unseen = 1
	# Heard from afar: a few groans where they gather.
	Sounds.play("mob/zombie/say", horde.center(), 2.0, randf_range(0.8, 1.0))
