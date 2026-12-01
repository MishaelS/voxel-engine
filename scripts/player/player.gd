class_name Player
extends Node3D
## The player: movement with the physics of the classic game, the camera
## (eyes), the game mode and the inventory.
##
## Movement runs at a fixed 20 steps per second with the classic constants
## (velocities are in blocks per tick) and is interpolated between steps for
## rendering, so it feels the same at any frame rate:
## - walking: ground acceleration 0.1 scaled by ground friction (0.6, ice
##   0.98), air control 0.02, gravity 0.08 with drag 0.98, jump 0.42;
## - sneaking (Shift): x0.3 speed, eyes slightly lower, can't walk off edges;
## - stepping up 0.6 blocks without jumping is allowed (like slabs later);
## - swimming: slow, gravity 0.02, Space swims up;
## - creative flying (double-tap Space): Space / Shift up and down, ends on
##   landing;
## - view bobbing while walking.
## Collision is box vs. block grid (the player is 0.6 x 1.8 x 0.6, eyes at
## 1.62), resolved axis by axis: Y, then X, then Z. The node's position is
## the feet; setting it from outside (spawn, /tp) teleports.

signal game_mode_changed(mode: GameMode)
## Health went to 0 (survival); the death screen offers to respawn.
signal died
## A message for the chat ("You can only sleep at night").
signal message(text: String)
## A short note over the hotbar (the action bar: "You can only sleep at night").
signal status_message(text: String)

enum GameMode { SURVIVAL, CREATIVE }

const TICK := 1.0 / 20.0
const HALF_WIDTH := 0.3
const HEIGHT := 1.8
const EYE_HEIGHT := 1.62
const SNEAK_EYE_DROP := 0.08
const STEP_HEIGHT := 0.6
const GRAVITY := 0.08
const AIR_DRAG := 0.98
const JUMP_VELOCITY := 0.42
const WALK_ACCELERATION := 0.1
const AIR_ACCELERATION := 0.02
const SNEAK_FACTOR := 0.3
const FLY_ACCELERATION := 0.05
const FLY_VERTICAL := 0.15
const DOUBLE_TAP_TICKS := 7
## Reach for breaking / placing: 4.5 blocks in survival, 5 in creative.
const REACH_SURVIVAL := 4.5
const REACH_CREATIVE := 5.0
const MOUSE_SENSITIVITY := 0.002
const MAX_HEALTH := 20
const HURT_TICKS := 10
## After a hit no damage is taken for 20 ticks, except a stronger hit in
## the first half (only the difference counts), like the classic game.
const INVULNERABLE_TICKS := 20
## Ticks of the death animation (the view falls over).
const DEATH_TICKS := 20
## Falls longer than this many blocks hurt: 1 half heart per extra block.
const SAFE_FALL := 3.0
## Below this height the void hurts (4 per half second), even in creative.
## How far behind the eyes the third-person camera is (blocks).
const THIRD_PERSON_DISTANCE := 4.0
## Ticks of air under water (15 seconds).
const MAX_AIR := 300
const VOID_Y := -64.0
## Ticks asleep before the night is skipped (the classic 100).
const SLEEP_TICKS := 100
## Blocks in a new player's hotbar (registry names).
const STARTING_BLOCKS := [
	"grass_plains", "dirt", "stone", "cobblestone", "oak_planks",
	"oak_log", "glass", "oak_leaves", "sand",
]

@export var world: VoxelWorld
@export var game_mode: GameMode = GameMode.CREATIVE:
	set(value):
		game_mode = value
		if value != GameMode.CREATIVE:
			flying = false
		game_mode_changed.emit(value)

var inventory := Inventory.new()
## Worn armor: 0 helmet, 1 chestplate, 2 leggings, 3 boots.
var armor := Inventory.new(4)
## Hotbar slot in hand (0..8).
var selected_slot := 0
var camera: Camera3D
## The block drawn in the hand (child of the camera).
var held_item: HeldItem
## The player's body with its armor, seen in the third-person view.
var body: PlayerModel
## F5: the camera behind the player, like the classic game; pressed again,
## in front of it looking back at it (`front_view`); a third time, the eyes.
var third_person := false
var front_view := false
var _shadow: BlobShadow
## Arrows stuck in the player (StuckArrows: drawn on the body); one falls
## out every 20 * (30 - count) ticks, like the modern game's.
var stuck_arrows := 0
var _arrow_timer := 0


func stick_arrow() -> void:
	stuck_arrows = mini(stuck_arrows + 1, StuckArrows.MOST)
	_arrow_timer = 20 * (30 - stuck_arrows)


## Ticks lived since the last death (ZombieHordes: the longer, the more
## zombies and hordes). Saved.
var alive_ticks := 0
## The creature being ridden (a saddled pig), or null.
var vehicle: Entity
## The bobber of the cast fishing rod, or null.
var fishing_bobber: FishingBobber
## The map in hand (shown instead of the held item).
var map_view: MapView

## Velocity in blocks per tick.
var velocity := Vector3.ZERO
var on_ground := false
var flying := false
## Creative flying faster while Ctrl ("sprint") is held: FAST_FLYING times.
const FAST_FLYING := 3.0
var fast_flying := false
## Health in half hearts (20 = 10 hearts), like the classic game. Only
## survival takes damage (falling, the void).
var health := MAX_HEALTH
var dead := false
## Ticks left of the hurt effect (camera tilt, blinking hearts); no new
## damage while it lasts.
var hurt_ticks := 0
## Ticks since death (the death animation).
var death_ticks := 0
var _armor_remainder := 0
var _mount_start := Vector3.ZERO
## Air left under water (ticks), like the classic game: 300 = full.
var air := MAX_AIR
var _invulnerable := 0
var _last_damage := 0
var sneaking := false
var in_water := false
var in_lava := false
## Ticks the player keeps burning (lava sets on fire for 15 s), like the
## classic game: 1 damage per second; water puts it out.
var fire_ticks := 0
## How fast the current pushes (blocks per tick per tick), the classic 0.014.
const CURRENT_PUSH := 0.014
const FIRE_TICKS := 300
const LAVA_DAMAGE := 4
var horizontal_collision := false
## Where the player respawns: the last bed slept in (INF = world spawn).
var spawn_point := Vector3.INF
## Asleep in a bed (ticks asleep), like the classic game.
var sleeping := false
var sleep_ticks := 0
## Whether the eyes are at the bed's height (they jump there and back).
var _eye_asleep := false
## Ticks the bow has been drawn (-1 = not drawing), for the hand, the
## icon, the third-person arms and the view zooming in.
var bow_pull := -1.0
## Eating progress 0..1 (-1 = not eating), for the hand animation.
var eating := -1.0
var _bed := Vector3i.ZERO
var _fire: TextureRect
var _pumpkin_view: TextureRect
## The block the view is stuck in (survival), its picture over the whole
## view, darkened, like the classic game (no seeing through walls).
var _in_wall_view: TextureRect
var _in_wall_block := -1

# Physics state in 64-bit floats (Vector3 is 32-bit: not precise enough for
# collision far from the origin). Feet, center of the box.
var _x := 0.0
var _y := 0.0
var _z := 0.0
var _prev := Vector3.ZERO
var _fall_distance := 0.0
var _accumulator := 0.0
var _last_rendered := Vector3.INF
var _yaw := 0.0
var _pitch := 0.0
var _jump_tap := 0  # ticks left to double-tap jump (toggle flying)
var _eye := EYE_HEIGHT
# View bobbing and FOV (previous / current tick values, interpolated).
var _walked := 0.0
var _next_step := 1.0
var _prev_walked := 0.0
var _bob := 0.0
var _prev_bob := 0.0
var _fov_factor := 1.0
var _prev_fov_factor := 1.0


func _ready() -> void:
	camera = get_node_or_null("Camera")
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera"
		add_child(camera)
	camera.current = true
	held_item = HeldItem.new()
	held_item.player = self
	camera.add_child(held_item)
	var animations := ItemAnimations.new()
	animations.player = self
	add_child(animations)
	body = PlayerModel.new()
	body.player = self
	body.visible = false
	add_child(body)
	_yaw = rotation.y
	rotation = Vector3(0, _yaw, 0)
	_teleported()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	map_view = MapView.new()
	map_view.player = self
	layer.add_child(map_view)
	layer.add_child(PlayerList.new()) # Tab in a network game
	layer.add_child(ConnectionIndicator.new()) # "Bad connection" in a network game
	layer.add_child(AchievementToast.new())
	# The view's own overlays (flames, the pumpkin) under the HUD and the
	# menus (the UI layer is 1): they used to cover the pause menu.
	var view_layer := CanvasLayer.new()
	view_layer.layer = 0
	add_child(view_layer)
	# Burning: flames rise from the bottom of the screen.
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.85, 0.2, 0.0))
	gradient.set_color(1, Color(1.0, 0.35, 0.0, 0.85))
	gradient.add_point(0.6, Color(1.0, 0.55, 0.05, 0.25))
	var flames := GradientTexture2D.new()
	flames.gradient = gradient
	flames.fill_from = Vector2(0.5, 0.45)
	flames.fill_to = Vector2(0.5, 1.0)
	_fire = TextureRect.new()
	_fire.texture = flames
	_fire.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fire.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fire.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fire.visible = false
	view_layer.add_child(_fire)
	# Wearing a carved pumpkin: looking out through its eyes (first person).
	_pumpkin_view = TextureRect.new()
	_pumpkin_view.texture = TexturePacks.load_texture("res://assets/textures/misc/pumpkinblur.png")
	_pumpkin_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pumpkin_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pumpkin_view.stretch_mode = TextureRect.STRETCH_SCALE
	_pumpkin_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pumpkin_view.visible = false
	view_layer.add_child(_pumpkin_view)
	_in_wall_view = TextureRect.new()
	_in_wall_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_in_wall_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_in_wall_view.stretch_mode = TextureRect.STRETCH_SCALE
	_in_wall_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_in_wall_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_in_wall_view.modulate = Color(0.1, 0.1, 0.1)
	_in_wall_view.visible = false
	view_layer.add_child(_in_wall_view)
	var save := WorldSave.current
	if save:
		game_mode = save.game_mode as GameMode
	var saved: Dictionary = save.state.get("player", {}) if save else {}
	if not saved.is_empty():
		load_state(saved)
	elif is_creative():
		# A new creative world starts with some blocks; survival with nothing.
		for block_name: String in STARTING_BLOCKS:
			inventory.add(Blocks.id_of(block_name), 1)


## A chest or a furnace carried in both hands (Shift + RMB on a single
## chest or a furnace with an empty hand, BlockInteraction): {"family":
## "chest" / "furnace" / "furnace_lit", "entity": its block entity - what is
## in it, a furnace's fire and progress (empty on a network client: the
## host keeps it)}, or empty. While it is carried the hotbar slot it was
## taken with is locked (Inventory.locked: nothing goes in, no other slot
## can be chosen), nothing can be broken, hit or used, a furnace does not
## burn on; RMB puts it down with everything inside.
var carried := {}


func carrying() -> bool:
	return not carried.is_empty()


func carry(family: String, entity: Dictionary) -> void:
	carried = {"family": family, "entity": entity}
	inventory.locked = selected_slot
	inventory.changed.emit()


## Lets the carried block go (BlockInteraction puts it down).
func put_carried() -> void:
	carried = {}
	inventory.locked = -1
	inventory.changed.emit()


## Player state for the world save (the position is restored by VoxelWorld).
func save_state() -> Dictionary:
	var state := {
		"position": Vector3(_x, _y, _z), "yaw": _yaw, "pitch": _pitch,
		"flying": flying, "selected_slot": selected_slot,
		"inventory": inventory.save_state(), "armor": armor.save_state(), "spawn": spawn_point,
		"health": health if not dead else MAX_HEALTH,
		"heal_pending": heal_pending if not dead else 0,
		"poison": poison if not dead else 0,
		"alive_ticks": alive_ticks if not dead else 0,
	}
	if carrying() and not (carried.entity as Dictionary).is_empty():
		var entity: Dictionary = carried.entity
		state["carried"] = {"family": carried.family, "inventory": (entity.inventory as Inventory).save_state(),
			"burn": entity.get("burn", 0), "burn_total": entity.get("burn_total", 0), "cook": entity.get("cook", 0)}
	return state


func load_state(saved: Dictionary) -> void:
	_yaw = saved.get("yaw", _yaw)
	_pitch = saved.get("pitch", 0.0)
	flying = saved.get("flying", false) and is_creative()
	selected_slot = saved.get("selected_slot", 0)
	health = clampi(saved.get("health", MAX_HEALTH), 1, MAX_HEALTH)
	spawn_point = saved.get("spawn", Vector3.INF)
	alive_ticks = int(saved.get("alive_ticks", 0))
	heal_pending = clampi(int(saved.get("heal_pending", 0)), 0, MAX_HEALTH)
	poison = clampi(int(saved.get("poison", 0)), 0, POISON_POINTS)
	_heal_timer = HEAL_TICKS
	_poison_timer = POISON_TICKS
	if saved.has("armor"):
		armor.load_state(saved.armor)
	if saved.has("inventory"):
		inventory.load_state(saved.inventory)
	else: # older saves
		inventory.load_state({"ids": saved.get("inventory_ids", PackedInt32Array()),
			"counts": saved.get("inventory_counts", PackedInt32Array())})
	var kept: Variant = saved.get("carried")
	if kept is Dictionary and kept.get("inventory") is Dictionary and inventory.count_at(selected_slot) == 0 and not (world and world.remote):
		var family := str(kept.get("family", "chest"))
		if not family in ["chest", "furnace", "furnace_lit"]:
			family = "chest"
		var contents := Inventory.new(VoxelWorld.CHEST_SIZE if family == "chest" else VoxelWorld.FURNACE_SIZE)
		contents.load_state(kept.inventory)
		var entity := {"type": "chest" if family == "chest" else "furnace", "inventory": contents}
		if family != "chest":
			entity.merge({"burn": int(kept.get("burn", 0)), "burn_total": int(kept.get("burn_total", 0)), "cook": int(kept.get("cook", 0))})
		carry(family, entity)


func is_creative() -> bool:
	return game_mode == GameMode.CREATIVE


func held_block() -> int:
	return inventory.id_at(selected_slot)


## Throws items out in front of the player (Q, or out of the inventory window).
func throw_items(id: int, count: int, damage: int = 0) -> void:
	if world and id != Blocks.AIR and count > 0:
		Stats.add("drops", count)
		world.items.throw_from(eye_position(), look_direction(), id, count, damage)


## Where to respawn: at the bed if it is still there and there is room -
## on it, or beside it within BED_ROOM blocks (the nearest spot on solid
## ground with room for the player); else (the bed gone, or walled in) the
## world spawn, with the classic game's message.
const BED_ROOM := 2


func spawn_position() -> Vector3:
	if world and spawn_point != Vector3.INF:
		var bed := Vector3i(spawn_point.floor())
		var id := world.get_block(bed)
		if Blocks.family_of(id).begins_with("bed_"):
			var spot: Variant = _room_at_bed(bed, id)
			if spot != null:
				return spot
		spawn_point = Vector3.INF
		message.emit(Lang.t("Your home bed was missing or obstructed"))
	return world.find_spawn() if world else Vector3.ZERO


## A place to stand at the bed (its feet), or null: on the bed if its two
## cells above are free, else the nearest free spot around its two halves.
func _room_at_bed(bed: Vector3i, id: int) -> Variant:
	var direction := Blocks.FACING_DIRECTIONS[Blocks.facing_table[id]]
	var other := bed + (direction if Blocks.family_of(id) == "bed_foot" else -direction)
	var halves: Array[Vector3i] = [bed]
	if Blocks.family_of(world.get_block(other)).begins_with("bed_"):
		halves.append(other)
	for half in halves:
		if _room_free(half + Vector3i.UP) and _room_free(half + Vector3i(0, 2, 0)):
			return Vector3(half) + Vector3(0.5, Blocks.height_table[world.get_block(half)], 0.5)
	var best: Variant = null
	var best_distance := INF
	for half in halves:
		for dy in range(-1, 2):
			for dz in range(-BED_ROOM, BED_ROOM + 1):
				for dx in range(-BED_ROOM, BED_ROOM + 1):
					var feet := half + Vector3i(dx, dy, dz)
					if feet in halves:
						continue
					var below := world.get_block(feet + Vector3i.DOWN)
					var top := Blocks.top_at(below, 0.5, 0.5)
					if top <= 0.0 or top > 1.0 or Blocks.liquid_table[below] == 1 or Blocks.family_of(below).begins_with("bed_") \
							or not _room_free(feet) or not _room_free(feet + Vector3i.UP):
						continue # (on solid ground, not a fence; room for the body)
					var distance := Vector3(dx, dy * 2, dz).length()
					if distance < best_distance:
						best_distance = distance
						best = Vector3(feet) + Vector3(0.5, top - 1.0, 0.5)
	return best


## Room for the player in a cell: nothing solid, no liquid, nothing that hurts.
func _room_free(cell: Vector3i) -> bool:
	var id := world.get_block(cell)
	if id == Blocks.AIR:
		return true
	var family := Blocks.family_of(id)
	return Blocks.collides_table[id] == 0 and Blocks.liquid_table[id] == 0 and family != "fire" and family != "cactus"


## The bed slept in (its head half).
func bed_position() -> Vector3i:
	return _bed


## Lies down in the bed at `bed` (its head half) like the classic game:
## only at night, close to it and with no monsters near (Nightmares); the
## bed becomes the spawn point; after SLEEP_TICKS the night is skipped to
## the morning (unless a nightmare comes).
func sleep_in(bed: Vector3i) -> void:
	if world == null or sleeping or dead:
		return
	if not DayNightCycle.is_night(world.clock.day_time):
		status_message.emit(Lang.t("You can only sleep at night"))
		return
	if Vector3(bed).distance_to(global_position) > 3.0:
		status_message.emit(Lang.t("You may not rest now, the bed is too far away"))
		return
	if Nightmares.monsters_near(world, bed):
		status_message.emit(Lang.t("You may not rest now, there are monsters nearby"))
		return
	sleeping = true
	Stats.grant("sleepyhead")
	sleep_ticks = 0
	_bed = bed
	spawn_point = Vector3(bed) + Vector3(0.5, 0.0, 0.5)
	velocity = Vector3.ZERO
	global_position = Vector3(bed) + Vector3(0.5, Blocks.height_table[world.get_block(bed)], 0.5)
	_teleported()
	# Lying on the back, the view fixed along the bed toward its foot (the
	# mouse doesn't turn it, see _unhandled_input); the cursor is for the
	# sleep screen (SleepScreen).
	var bed_id := world.get_block(bed)
	var toward_foot := -Vector3(Blocks.FACING_DIRECTIONS[Blocks.facing_table[bed_id]])
	_yaw = atan2(-toward_foot.x, -toward_foot.z)
	_pitch = 0.0
	rotation = Vector3(0, _yaw, 0)
	GameInput.capture(false)


func wake_up() -> void:
	if not sleeping:
		return
	sleeping = false
	sleep_ticks = 0
	if not dead and not GameInput.is_blocked() and not get_tree().paused:
		GameInput.capture(true) # back to playing


## How dark the screen is while falling asleep (0..0.95), for SleepScreen.
func sleep_darkness() -> float:
	if not sleeping:
		return 0.0
	return clampf((sleep_ticks + _accumulator / TICK) / SLEEP_TICKS, 0.0, 1.0) * 0.95


## Arm swing (breaking, placing), shown by the block in hand; `continuous`
## while breaking (HeldItem.swing).
func swing(continuous: bool = false) -> void:
	if held_item.swing(continuous):
		Net.swung() # shown on the others' screens (each swing once)


func reach() -> float:
	return REACH_CREATIVE if is_creative() else REACH_SURVIVAL


## Eye position and look direction without view bobbing (for targeting).
func eye_position() -> Vector3:
	return global_position + Vector3(0, _eye, 0)


## Up / down view angle (radians, up is positive).
func pitch() -> float:
	return _pitch


func look_direction() -> Vector3:
	return Vector3(-sin(_yaw) * cos(_pitch), sin(_pitch), -cos(_yaw) * cos(_pitch))


## True if a block at `pos` would overlap the player (placing is refused).
func intersects_block(pos: Vector3i) -> bool:
	return _x + HALF_WIDTH > pos.x and _x - HALF_WIDTH < pos.x + 1 \
		and _y + HEIGHT > pos.y and _y < pos.y + 1 \
		and _z + HALF_WIDTH > pos.z and _z - HALF_WIDTH < pos.z + 1


## Whether block `id` at `pos` would overlap the player: by its collision
## boxes (a ladder or a trapdoor on the cell's side), a full cell without.
func intersects_shape(pos: Vector3i, id: int) -> bool:
	var boxes := Blocks.get_type(id).collision_boxes
	if boxes.is_empty():
		return intersects_block(pos)
	var body := AABB(Vector3(_x - HALF_WIDTH, _y, _z - HALF_WIDTH), Vector3(HALF_WIDTH * 2.0, HEIGHT, HALF_WIDTH * 2.0))
	for box in boxes:
		if body.intersects(AABB(box.position + Vector3(pos), box.size)):
			return true
	return false


# --- Input ----------------------------------------------------------------------

## Turns the view by a mouse's (or a finger's, TouchControls) move.
func turn(relative: Vector2) -> void:
	var sensitivity: float = MOUSE_SENSITIVITY * Settings.get_value("mouse_sensitivity") / 100.0
	var invert := -1.0 if Settings.get_value("invert_mouse") else 1.0
	_yaw -= relative.x * sensitivity
	_pitch = clampf(_pitch - relative.y * sensitivity * invert, -PI / 2 + 0.001, PI / 2 - 0.001)


func _unhandled_input(event: InputEvent) -> void:
	if GameInput.is_blocked():
		return
	if GameInput.touch:
		pass # (Phone: TouchControls turns the view and captures by itself)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not GameInput.is_captured() and not sleeping:
			GameInput.capture(true)
			get_viewport().set_input_as_handled() # this click only captures
	elif event is InputEventMouseMotion and GameInput.is_captured() and not sleeping:
		turn(event.relative)
	elif event.is_action_pressed("toggle_perspective") and not event.is_echo():
		# Eyes -> behind -> in front -> eyes.
		if not third_person:
			third_person = true
		elif not front_view:
			front_view = true
		else:
			third_person = false
			front_view = false
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("jump") and not event.is_echo():
		if is_creative():
			if _jump_tap > 0:
				flying = not flying
				_jump_tap = 0
			else:
				_jump_tap = DOUBLE_TAP_TICKS


# --- Frame: interpolation and camera ------------------------------------------

func _process(delta: float) -> void:
	if global_position.distance_squared_to(_last_rendered) > 1e-6:
		_teleported() # moved from outside (spawn, /tp)
	_accumulator += delta
	var steps := 0
	while _accumulator >= TICK and steps < 10:
		_accumulator -= TICK
		_tick()
		steps += 1
	if steps == 10:
		_accumulator = 0.0
	var alpha := _accumulator / TICK
	var current := Vector3(_x, _y, _z)
	global_position = _prev.lerp(current, alpha)
	if vehicle and not vehicle.removed:
		# Riding: drawn on the seat where the vehicle is drawn (it ticks on the
		# world's clock, the player on its own: following the ticks the seat
		# jumped against the boat or cart every frame).
		global_position = vehicle.render_feet() + Vector3(0, seat_offset(), 0)
	_last_rendered = global_position
	rotation = Vector3(0, _yaw, 0)
	_update_camera(alpha, delta)
	if world and eyes_in_water():
		Sounds.keep_underwater() # (heard through the water: muffled)
	_acoustics_timer -= delta
	if world and _acoustics_timer <= 0.0:
		_acoustics_timer = 0.25
		_update_acoustics()
	_pumpkin_view.visible = not third_person and not dead and armor.count_at(0) > 0 \
		and Items.is_block(armor.id_at(0)) and Items.armor_slot_of(armor.id_at(0)) == 0
	_show_in_wall()
	_fire.visible = fire_ticks > 0 and not dead
	if _fire.visible:
		_fire.modulate.a = 0.75 + 0.25 * sin(Time.get_ticks_msec() / 60.0)


func _teleported() -> void:
	_x = global_position.x
	_y = global_position.y
	_z = global_position.z
	_prev = global_position
	_last_rendered = global_position
	velocity = Vector3.ZERO
	_accumulator = 0.0
	_fall_distance = 0.0


## The view shaking (0..1.5), from a blast near by (Explosion.effects);
## dies away in under a second.
var _shake := 0.0


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _update_camera(alpha: float, delta: float) -> void:
	var target_eye := EYE_HEIGHT - (SNEAK_EYE_DROP if sneaking else 0.0)
	if sleeping:
		target_eye = 0.25 # lying in the bed
	if sleeping != _eye_asleep:
		# Into the bed and out of it at once, like the game (no sliding view).
		_eye_asleep = sleeping
		_eye = target_eye
	_eye = move_toward(_eye, target_eye, delta * 1.0)
	var eye := _eye
	var death_roll := 0.0
	if dead:
		# The classic death: the body falls over sideways, the view with it.
		var t := minf((death_ticks + alpha) / DEATH_TICKS, 1.0)
		t = sqrt(t)
		eye = lerpf(_eye, 0.2, t)
		death_roll = deg_to_rad(40.0) * t
	var transform_3d := Transform3D(Basis(Vector3.BACK, death_roll) * Basis(Vector3.RIGHT, _pitch), Vector3(0, eye, 0))
	if Settings.get_value("view_bobbing"):
		# The classic view bobbing: a figure-eight sway that follows steps.
		var walked := -lerpf(_prev_walked, _walked, alpha)
		var bob := lerpf(_prev_bob, _bob, alpha)
		var phase := walked * PI
		var sway := Transform3D(Basis(), Vector3(sin(phase) * bob * 0.5, -absf(cos(phase) * bob), 0))
		sway = sway * Transform3D(Basis(Vector3.BACK, deg_to_rad(sin(phase) * bob * 3.0)), Vector3.ZERO)
		sway = sway * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(absf(cos(phase - 0.2) * bob) * 5.0)), Vector3.ZERO)
		transform_3d = Transform3D(Basis(), transform_3d.origin) * sway * Transform3D(transform_3d.basis, Vector3.ZERO)
	if _shake > 0.0:
		# A blast near by: the view jolts about and settles.
		var jolt := _shake * _shake
		transform_3d = Transform3D(Basis(Vector3.BACK, deg_to_rad(randf_range(-4.0, 4.0) * jolt)) * Basis(Vector3.RIGHT, deg_to_rad(randf_range(-2.5, 2.5) * jolt)),
			Vector3(randf_range(-0.06, 0.06), randf_range(-0.06, 0.06), 0) * jolt) * transform_3d
		_shake = move_toward(_shake, 0.0, delta * 1.8)
	if hurt_ticks > 0:
		# The classic hurt tilt: a quick roll that settles back.
		var f := clampf((hurt_ticks - alpha) / HURT_TICKS, 0.0, 1.0)
		var roll := sin(f * f * f * f * PI) * deg_to_rad(14.0)
		transform_3d = Transform3D(Basis(Vector3.BACK, -roll), Vector3.ZERO) * transform_3d
	if third_person:
		# The classic third-person view: 4 blocks behind the eyes (or in
		# front of them, turned round to look at the player), closer when a
		# block is in the way.
		var back := Basis(Vector3.RIGHT, _pitch) * Vector3(0, 0, THIRD_PERSON_DISTANCE)
		if front_view:
			back = -back
			transform_3d.basis = transform_3d.basis * Basis(Vector3.UP, PI)
		var eye_point := global_position + Vector3(0, eye, 0)
		var distance := THIRD_PERSON_DISTANCE
		if world:
			var hit := world.raycast(eye_point, global_basis * back, THIRD_PERSON_DISTANCE)
			if hit.get("hit", false):
				distance = maxf(float(hit.distance) - 0.3, 0.3)
		transform_3d.origin += back.normalized() * distance
	body.visible = third_person # asleep too: lying in the bed
	# Beta's round shadow under the player, seen in the third-person view.
	if third_person and not dead and not sleeping and world:
		if _shadow == null:
			_shadow = BlobShadow.new()
			add_child(_shadow)
		_shadow.lay(world, [[global_position, 0.5]])
	elif _shadow:
		_shadow.visible = false
	held_item.covered = body.visible
	camera.transform = transform_3d
	var base_fov: float = Settings.get_value("fov")
	camera.fov = clampf(base_fov * lerpf(_prev_fov_factor, _fov_factor, alpha), 1.0, 170.0)


# --- Tick: physics ----------------------------------------------------------------

func _tick() -> void:
	if not dead:
		_count_movement()
		alive_ticks += 1
		_tick_healing()
		if stuck_arrows > 0:
			_arrow_timer -= 1
			if _arrow_timer <= 0:
				stuck_arrows -= 1
				_arrow_timer = 20 * (30 - stuck_arrows)
	_prev = Vector3(_x, _y, _z)
	_prev_walked = _walked
	_prev_bob = _bob
	_prev_fov_factor = _fov_factor
	_jump_tap = maxi(_jump_tap - 1, 0)
	hurt_ticks = maxi(hurt_ticks - 1, 0)
	_invulnerable = maxi(_invulnerable - 1, 0)
	if dead:
		death_ticks += 1
		return
	_update_health()
	if Settings.get_value("difficulty") == 0 and health < MAX_HEALTH and not dead and Engine.get_process_frames() % 20 == 0:
		heal(1) # peaceful: health comes back by itself
	if sleeping:
		_tick_sleep()
		return
	if vehicle:
		_tick_riding()
		return
	if world and not world.is_inside(Vector3i(floori(_x), 0, floori(_z))) and _y > 0.0:
		return # the ground is not loaded yet: wait in place

	var playing := not GameInput.is_blocked()
	var forward := 0.0
	var strafe := 0.0
	var jumping := false
	var sneak_key := false
	if playing:
		forward = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		strafe = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		jumping = Input.is_action_pressed("jump")
		sneak_key = Input.is_action_pressed("sneak")
		fast_flying = flying and is_creative() and Input.is_action_pressed("sprint")
	else:
		fast_flying = false
	sneaking = sneak_key and not flying
	if sneaking:
		forward *= SNEAK_FACTOR
		strafe *= SNEAK_FACTOR
	forward *= 0.98
	strafe *= 0.98
	var was_in_water := in_water
	in_water = _touches_liquid_at(_x, _y, _z, "water")
	if in_water and not was_in_water and velocity.y < -0.2:
		# Falling into water: a splash, louder the faster.
		Sounds.play("random/splash", Vector3(_x, _y, _z), clampf(-velocity.y, 0.2, 1.0), randf_range(0.6, 1.4))
	in_lava = _touches_liquid_at(_x, _y, _z, "lava")
	_burn()

	if flying:
		var vertical_push := FLY_VERTICAL * (FAST_FLYING if fast_flying else 1.0)
		if sneak_key:
			velocity.y -= vertical_push
		if jumping:
			velocity.y += vertical_push

	var start_x := _x
	var start_z := _z
	if (in_water or in_lava) and not flying:
		if jumping:
			velocity.y += 0.04
		_move_relative(strafe, forward, AIR_ACCELERATION)
		if in_water:
			velocity += _current() * CURRENT_PUSH
		_move(velocity)
		# Lava is thicker than water: much slower.
		velocity *= 0.5 if in_lava else 0.8
		velocity.y -= 0.02
		if horizontal_collision and _fits(_x + velocity.x, _y + velocity.y + 0.6, _z + velocity.z):
			velocity.y = 0.3 # climb out onto the shore
	else:
		if jumping and on_ground and not flying:
			velocity.y = JUMP_VELOCITY
			Stats.add("jumps")
		var friction := 0.91
		if on_ground:
			friction = _ground_slipperiness() * 0.91
		var acceleration := AIR_ACCELERATION
		if flying:
			acceleration = FLY_ACCELERATION * (FAST_FLYING if fast_flying else 1.0)
		elif on_ground:
			acceleration = WALK_ACCELERATION * 0.16277136 / (friction * friction * friction)
		_move_relative(strafe, forward, acceleration)
		# Ladders like the classic game: slow sideways, slow fall (none while
		# sneaking), walking into the ladder climbs it.
		var climbing := not flying and _on_ladder()
		if climbing:
			velocity.x = clampf(velocity.x, -0.15, 0.15)
			velocity.z = clampf(velocity.z, -0.15, 0.15)
			velocity.y = maxf(velocity.y, -0.15)
			if sneaking and velocity.y < 0.0:
				velocity.y = 0.0
			_fall_distance = 0.0
		var vertical := velocity.y
		_move(velocity)
		if climbing and horizontal_collision:
			velocity.y = 0.2
		if flying:
			velocity.y = vertical * 0.6
		else:
			velocity.y = (velocity.y - GRAVITY) * AIR_DRAG
		velocity.x *= friction
		velocity.z *= friction
		if _in_web():
			# Cobwebs hold you: almost no movement (the classic game).
			velocity.x *= 0.25
			velocity.y *= 0.05
			velocity.z *= 0.25
			_fall_distance = 0.0

	if flying and on_ground:
		flying = false # landed
	_track_fall()

	# View bobbing and FOV follow the movement of this tick.
	var moved := sqrt((_x - start_x) * (_x - start_x) + (_z - start_z) * (_z - start_z))
	_walked += moved * 0.6
	# A step sound every whole step (the classic distance), not while sneaking.
	if in_water and _walked > _next_step:
		# Swimming: Beta's splash every step's distance.
		_next_step = floorf(_walked) + 1.0
		Sounds.play_swim(Vector3(_x, _y, _z), velocity, "players")
	elif on_ground and not sneaking and not in_water and _walked > _next_step:
		_next_step = floorf(_walked) + 1.0
		var below := world.get_block(Vector3i(floori(_x), floori(_y - 0.2), floori(_z))) if world else Blocks.AIR
		if below != Blocks.AIR:
			Sounds.play_block("step", below, Vector3(_x, _y, _z), "players")
	var bob_target := minf(0.1, sqrt(velocity.x * velocity.x + velocity.z * velocity.z))
	if not on_ground or flying:
		bob_target = 0.0
	_bob += (bob_target - _bob) * 0.4
	var fov_target := 1.0
	if bow_pull >= 0.0:
		fov_target = 1.0 - BlockInteraction.bow_power(bow_pull) * 0.15 # the view zooms in while drawing
	if flying:
		fov_target *= 1.1 if not fast_flying else 1.2
	_fov_factor += (fov_target - _fov_factor) * 0.5


## Accelerates along the look direction (yaw only) like the classic game.
func _move_relative(strafe: float, forward: float, acceleration: float) -> void:
	var length := strafe * strafe + forward * forward
	if length < 1e-4:
		return
	length = maxf(sqrt(length), 1.0)
	var f := acceleration / length
	strafe *= f
	forward *= f
	var s := sin(_yaw)
	var c := cos(_yaw)
	velocity.x += strafe * c - forward * s
	velocity.z += -strafe * s - forward * c


# --- Collision ----------------------------------------------------------------------

## Moves by `motion` (blocks), sliding along blocks, stepping up to
## STEP_HEIGHT and (while sneaking) not walking off edges.
func _move(motion: Vector3) -> void:
	var dx := motion.x
	var dy := motion.y
	var dz := motion.z

	if sneaking and on_ground:
		# Shrink the move until there is ground under the player again.
		while dx != 0.0 and _free(_x + dx, _y - 1.0, _z):
			dx = 0.0 if absf(dx) < 0.05 else dx - signf(dx) * 0.05
		while dz != 0.0 and _free(_x, _y - 1.0, _z + dz):
			dz = 0.0 if absf(dz) < 0.05 else dz - signf(dz) * 0.05
		while dx != 0.0 and dz != 0.0 and _free(_x + dx, _y - 1.0, _z + dz):
			dx = 0.0 if absf(dx) < 0.05 else dx - signf(dx) * 0.05
			dz = 0.0 if absf(dz) < 0.05 else dz - signf(dz) * 0.05

	var wanted_x := dx
	var wanted_y := dy
	var wanted_z := dz
	var result := _sweep(_x, _y, _z, dx, dy, dz)

	# Step up: retry the horizontal move from STEP_HEIGHT higher, then settle
	# down; keep it if it got further.
	var blocked := result[0] != wanted_x or result[2] != wanted_z
	if blocked and (on_ground or (wanted_y < 0.0 and result[1] != wanted_y)):
		var up := _sweep(_x, _y, _z, 0.0, STEP_HEIGHT, 0.0)
		var side := _sweep(_x, _y + up[1], _z, wanted_x, 0.0, wanted_z)
		var down := _sweep(_x + side[0], _y + up[1], _z + side[2], 0.0, -up[1] + minf(wanted_y, 0.0), 0.0)
		if side[0] * side[0] + side[2] * side[2] > result[0] * result[0] + result[2] * result[2]:
			result = PackedFloat64Array([side[0], up[1] + down[1], side[2]])

	_x += result[0]
	_y += result[1]
	_z += result[2]
	horizontal_collision = result[0] != wanted_x or result[2] != wanted_z
	on_ground = wanted_y < 0.0 and result[1] != wanted_y
	if result[0] != wanted_x:
		velocity.x = 0.0
	if result[2] != wanted_z:
		velocity.z = 0.0
	if result[1] != wanted_y:
		velocity.y = 0.0


## The part of the move (dx, dy, dz) possible from feet (x, y, z), see
## EntityPhysics.sweep().
func _sweep(x: float, y: float, z: float, dx: float, dy: float, dz: float) -> PackedFloat64Array:
	return EntityPhysics.sweep(world, x, y, z, HALF_WIDTH, HEIGHT, dx, dy, dz)


func _solid_blocks(min_x: float, min_y: float, min_z: float, max_x: float, max_y: float, max_z: float) -> Array[AABB]:
	return EntityPhysics.solid_boxes(world, min_x, min_y, min_z, max_x, max_y, max_z)


## True if the player's box at feet (x, y, z) touches no solid block.
func _free(x: float, y: float, z: float) -> bool:
	const E := 0.001
	return _solid_blocks(x - HALF_WIDTH + E, y + E, z - HALF_WIDTH + E,
		x + HALF_WIDTH - E, y + HEIGHT - E, z + HALF_WIDTH - E).is_empty()


func _fits(x: float, y: float, z: float) -> bool:
	return _free(x, y, z) and not _touches_liquid_at(x, y, z, "water") and not _touches_liquid_at(x, y, z, "lava")


## Liquid of a family ("water", "lava") inside the box shrunk by 0.4
## vertically (the classic check: feet and head have to be really in it).
func _touches_liquid_at(x: float, y: float, z: float, family: String) -> bool:
	if world == null:
		return false
	var liquid := Blocks.liquid_table
	for by in range(floori(y + 0.4), floori(y + HEIGHT - 0.4) + 1):
		for bz in range(floori(z - HALF_WIDTH + 0.001), floori(z + HALF_WIDTH - 0.001) + 1):
			for bx in range(floori(x - HALF_WIDTH + 0.001), floori(x + HALF_WIDTH - 0.001) + 1):
				var id := world.get_block(Vector3i(bx, by, bz))
				if (liquid[id] == 1 and Blocks.family_of(id) == family) or (family == "water" and Blocks.dry_table[id] >= 0):
					return true # (water in a block too)
	return false


## On a ladder: the block at the feet is climbable, or (like the modern
## game) an open trapdoor over a ladder on the same wall - up through it
## without having to jump off the ladder.
func _on_ladder() -> bool:
	if world == null:
		return false
	var cell := Vector3i(floori(_x), floori(_y), floori(_z))
	var id := world.get_block(cell)
	if Blocks.get_type(id).climbable:
		return true
	if Blocks.family_of(id) in ["trapdoor_open", "trapdoor_top_open"]:
		var below := world.get_block(cell + Vector3i.DOWN)
		return Blocks.family_of(below) == "ladder" and Blocks.facing_table[below] == Blocks.facing_table[id]
	return false


func _in_web() -> bool:
	if world == null:
		return false
	for y in [floori(_y + 0.1), floori(_y + 1.0)]:
		if Blocks.get_type(world.get_block(Vector3i(floori(_x), y, floori(_z)))).name == "cobweb":
			return true
	return false


## The push of flowing water on the player: the currents of all water
## blocks the box touches, as one direction (the classic game).
func _current() -> Vector3:
	var flow := Vector3.ZERO
	for by in range(floori(_y + 0.4), floori(_y + HEIGHT - 0.4) + 1):
		for bz in range(floori(_z - HALF_WIDTH + 0.001), floori(_z + HALF_WIDTH - 0.001) + 1):
			for bx in range(floori(_x - HALF_WIDTH + 0.001), floori(_x + HALF_WIDTH - 0.001) + 1):
				flow += LiquidBehavior.flow_vector(world, Vector3i(bx, by, bz))
	return flow.normalized() if flow.length_squared() > 1e-6 else Vector3.ZERO


## Lava hurts (4 at a time) and sets on fire; burning hurts 1 per second;
## water puts the fire out (the classic game). Creative players don't burn.
func _burn() -> void:
	if in_lava and not is_creative():
		damage(LAVA_DAMAGE)
		fire_ticks = FIRE_TICKS
	if EntityPhysics.touches_cactus(world, _x, _y, _z, HALF_WIDTH, HEIGHT):
		damage(1) # cactus pricks
	if not in_lava and not is_creative() and EntityPhysics.touches_fire(world, _x, _y, _z, HALF_WIDTH, HEIGHT):
		# Walking in fire: 1 damage and 8 seconds of burning (the classic game).
		damage(1)
		fire_ticks = maxi(fire_ticks, 160)
	if in_water or (world and WeatherEffects.rains_at(world, Vector3i(floori(_x), floori(_y + HEIGHT), floori(_z)))):
		fire_ticks = 0 # water and rain put the flames out
	if fire_ticks > 0:
		fire_ticks -= 1
		if world and fire_ticks % 3 == 0 and third_person:
			world.particles.burning(AABB(Vector3(_x - HALF_WIDTH, _y, _z - HALF_WIDTH), Vector3(HALF_WIDTH * 2.0, HEIGHT, HALF_WIDTH * 2.0)))
		if fire_ticks % 20 == 0 and not in_lava:
			damage(1)
	if is_creative():
		fire_ticks = 0


func _ground_slipperiness() -> float:
	if world == null:
		return 0.6
	var below := world.get_block(Vector3i(floori(_x), floori(_y - 0.5), floori(_z)))
	return Blocks.get_type(below).slipperiness if below != Blocks.AIR else 0.6


# --- Health ---------------------------------------------------------------------------

## Takes `amount` half hearts of damage, like the classic game: survival
## only (unless `always`, as for the void); for 20 ticks after a hit only a
## stronger hit counts (just the difference), and the hurt effect (camera
## tilt, blinking hearts) plays for full hits only.
func damage(amount: int, always: bool = false) -> void:
	if dead or amount <= 0 or (is_creative() and not always):
		return
	wake_up()
	if _invulnerable > INVULNERABLE_TICKS / 2:
		if amount <= _last_damage:
			return
		var taken := _through_armor(amount - _last_damage)
		health = maxi(health - taken, 0)
		Stats.add("damage_taken", taken)
		_last_damage = amount
	else:
		var taken := _through_armor(amount)
		health = maxi(health - taken, 0)
		Stats.add("damage_taken", taken)
		_last_damage = amount
		_invulnerable = INVULNERABLE_TICKS
		hurt_ticks = HURT_TICKS
	Sounds.play("damage/hurt", null, 1.0, Sounds.beta_pitch())
	if health == 0:
		_die()


## The armor bar like Beta 1.7.3 (0..20): the worn pieces' points, scaled
## down by how worn out they are.
func armor_value() -> int:
	var points := 0
	var left := 0
	var total := 0
	for slot in armor.size():
		var item := Items.get_type(armor.id_at(slot))
		if armor.count_at(slot) <= 0 or item == null or item.armor_slot < 0:
			continue
		points += item.armor
		total += item.durability
		left += item.durability - armor.damage_at(slot)
	if total == 0:
		return 0
	return (points - 1) * left / total + 1


## Armor takes (armor value) / 25 of each hit, like Beta 1.7.3 (the
## remainders add up), and every worn piece wears by the hit's damage.
func _through_armor(amount: int) -> int:
	var value := armor_value()
	if value <= 0:
		return amount
	for slot in armor.size():
		if armor.count_at(slot) > 0:
			armor.wear(slot, amount)
	var scaled := amount * (25 - value) + _armor_remainder
	_armor_remainder = scaled % 25
	return scaled / 25


## Opens a container's window (a chest minecart's chest).
func open_container(entity: Dictionary) -> void:
	var screens := get_tree().root.find_children("*", "InventoryScreen", true, false)
	if not screens.is_empty():
		(screens[0] as InventoryScreen).open_container(entity)


## Statistics of the last tick's movement, in centimeters like the game:
## walked, swum, climbed, fallen, flown or ridden; and "On A Rail".
func _count_movement() -> void:
	Stats.add("play_ticks")
	var moved := Vector3(_x, _y, _z) - _prev
	var flat := roundi(Vector2(moved.x, moved.z).length() * 100.0)
	if vehicle:
		var kind := vehicle.type_name()
		var key := "minecart_cm" if kind.ends_with("minecart") else ("boat_cm" if kind == "boat" else "pig_cm")
		Stats.add(key, roundi(moved.length() * 100.0))
		if kind.ends_with("minecart") and Vector2(_x - _mount_start.x, _z - _mount_start.z).length() >= 1000.0:
			Stats.grant("onARail")
		if kind == "pig" and vehicle.velocity.y < -0.5:
			Stats.grant("flyPig")
		if kind == "boat" and Stats.value("boat_cm") >= 10000:
			Stats.grant("sailor")
	elif flying:
		Stats.add("fly_cm", roundi(moved.length() * 100.0))
	elif in_water:
		Stats.add("swim_cm", roundi(moved.length() * 100.0))
	elif moved.y > 0.0 and _on_ladder():
		Stats.add("climb_cm", roundi(moved.y * 100.0))
	elif on_ground:
		Stats.add("walk_cm", flat)
	if moved.y < 0.0 and not flying and not in_water:
		Stats.add("fall_cm", roundi(-moved.y * 100.0))


## Gets on a saddled pig, a minecart or a boat, like the classic game.
func mount(creature: Entity) -> void:
	_mount_start = creature.feet()
	vehicle = creature
	velocity = Vector3.ZERO
	flying = false


## The rider's feet below the vehicle's seat: sitting, the hips (10 pixels
## up, the legs held straight ahead) rest on the seat.
const HIP_HEIGHT := 0.625


func seat_offset() -> float:
	return vehicle.seat_height() - HIP_HEIGHT if vehicle else 0.0


## Riding: sitting on the creature (it goes where it wants, like Beta's
## pigs); Shift gets off.
func _tick_riding() -> void:
	var off := not GameInput.is_blocked() and Input.is_action_pressed("sneak")
	if off or vehicle.removed or vehicle.is_dead():
		if vehicle.puppet:
			Net.send_dismount(vehicle.net_id) # the host's boat or cart
		var at := vehicle.feet() + Vector3(0, vehicle.height + 0.1, 0)
		vehicle = null
		_x = at.x
		_y = at.y
		_z = at.z
		velocity = Vector3.ZERO
		_fall_distance = 0.0
		return
	if vehicle.has_method("steer"):
		var forward := 0.0 if GameInput.is_blocked() else Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
		if vehicle.puppet:
			Net.send_steer(vehicle.net_id, forward, look_direction()) # the host rows it
		else:
			vehicle.call("steer", forward, look_direction())
	var seat := vehicle.feet() + Vector3(0, seat_offset(), 0)
	_x = seat.x
	_y = seat.y
	_z = seat.z
	velocity = Vector3.ZERO
	_fall_distance = 0.0
	sneaking = false
	in_water = _touches_liquid_at(_x, _y, _z, "water")


## Drowning and suffocating like Beta 1.7.3: with the eyes under water the
## air runs out (a tick at a time), then every second costs 2 health and
## bubbles rise; out of the water the air is back at once. The head inside
## a solid block hurts 1 at a time.
func _update_air() -> void:
	if is_creative() or world == null:
		air = MAX_AIR
		return
	if eyes_in_water():
		air -= 1
		if air == -20:
			air = 0
			for i in 8:
				world.particles.bubble(eye_position() + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.6)
			damage(2)
	else:
		air = MAX_AIR
	var head := world.get_block(Vector3i(eye_position().floor()))
	if head != Blocks.AIR and Blocks.is_opaque_table[head] == 1 and Blocks.collides_table[head] == 1 \
			and Blocks.shape_table[head] == BlockType.Shape.CUBE and not sleeping:
		damage(1)


## Whether the eyes are under water (below its surface in the eye's block).
## Caves and rooms echo (Sounds.set_space): rays from the eyes in 14
## directions find how closed in the player is (the share that meet a block
## within 24) and how big the space is (their mean length); no sky light at
## the eyes (whatever the time of day) makes it a cave or a room, so a wall
## or a tree outside doesn't echo. The walls the rays meet soak up some of
## the sound (REFLECTION): a stone cave rings, a wooden house echoes softly,
## a room of wool hardly at all. Not under water (muffled instead).
const ACOUSTIC_RANGE := 24.0
const ACOUSTIC_DIRECTIONS: Array[Vector3] = [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT,
	Vector3.FORWARD, Vector3.BACK, Vector3(1, 1, 1), Vector3(-1, 1, 1), Vector3(1, 1, -1), Vector3(-1, 1, -1),
	Vector3(1, -1, 1), Vector3(-1, -1, 1), Vector3(1, -1, -1), Vector3(-1, -1, -1)]
var _acoustics_timer := 0.0
var _surf_turn := false
## The surf (Sounds.set_surf): open water at sea level within SURF_RANGE
## (sampled every SURF_STEP blocks), louder the more of it there is, with
## the sky above the player and near the sea's height (not in a cave, deep
## down or high on a mountain).
const SURF_RANGE := 24
const SURF_STEP := 4


func _update_surf() -> void:
	var sea := world.sea_level
	if sea <= 0 or dead:
		Sounds.set_surf(0.0)
		return
	var eye := eye_position()
	var near_sea := clampf(1.0 - absf(eye.y - sea) / 24.0, 0.0, 1.0)
	var sky := world.get_light(Vector3i(eye.floor())) / 15.0
	if near_sea <= 0.0 or sky <= 0.0:
		Sounds.set_surf(0.0)
		return
	var water := 0
	var total := 0
	for dx in range(-SURF_RANGE, SURF_RANGE + 1, SURF_STEP):
		for dz in range(-SURF_RANGE, SURF_RANGE + 1, SURF_STEP):
			total += 1
			var cell := Vector3i(floori(eye.x) + dx, sea - 1, floori(eye.z) + dz)
			var id := world.get_block(cell)
			if Blocks.liquid_table[id] == 1 and Blocks.family_of(id) == "water" \
					and world.get_block(cell + Vector3i.UP) == Blocks.AIR:
				water += 1
	Sounds.set_surf(clampf(water / float(total) * 2.5, 0.0, 1.0) * near_sea * sky)
## How much of the sound a block's surface throws back (by its sound
## material; wooden blocks that sound like stone count as wood).
const REFLECTION := {"stone": 1.0, "glass": 0.95, "wood": 0.6, "gravel": 0.55, "sand": 0.5, "grass": 0.45,
	"snow": 0.3, "cloth": 0.12}
static var _reflection := PackedFloat32Array()


static func reflection(id: int) -> float:
	if _reflection.size() != Blocks.count():
		_reflection.resize(Blocks.count())
		for block_id in Blocks.count():
			var block := Blocks.get_type(block_id)
			var n := block.name
			var material := block.sound
			if n.begins_with("oak_") or n.begins_with("birch_") or n.begins_with("spruce_") or n.begins_with("wooden") \
					or n.begins_with("fence") or n.begins_with("bookshelf") or n.begins_with("ladder") \
					or n.contains("sign") or n.begins_with("trapdoor") or n == "note_block" or n == "jukebox":
				material = "wood"
			_reflection[block_id] = REFLECTION.get(material, 1.0)
	return _reflection[id]


func _update_acoustics() -> void:
	_surf_turn = not _surf_turn
	if _surf_turn:
		_update_surf()
	if eyes_in_water() or dead or not Settings.get_value("cave_echo"):
		Sounds.set_space(0.0, 0.3)
		return
	var eye := eye_position()
	var hits := 0
	var total := 0.0
	var reflected := 0.0
	for direction in ACOUSTIC_DIRECTIONS:
		var hit := world.raycast(eye, direction, ACOUSTIC_RANGE)
		if hit.get("hit", false):
			hits += 1
			total += float(hit.distance)
			reflected += reflection(int(hit.block))
		else:
			total += ACOUSTIC_RANGE
	var closed := clampf((hits / float(ACOUSTIC_DIRECTIONS.size()) - 0.5) / 0.4, 0.0, 1.0)
	var sky := world.get_light(Vector3i(eye.floor())) / 15.0
	var room := clampf(total / ACOUSTIC_DIRECTIONS.size() / 16.0, 0.0, 1.0)
	var walls := reflected / hits if hits > 0 else 1.0 # (what the walls are made of)
	Sounds.set_space(closed * (1.0 - sky) * lerpf(0.2, 1.0, walls), room, 1.0 - walls)


func eyes_in_water() -> bool:
	var eye := eye_position()
	var id := world.get_block(Vector3i(eye.floor())) if world else Blocks.AIR
	if Blocks.dry_table[id] >= 0:
		id = Blocks.id_of("water") # water in a block: still water
	if Blocks.liquid_table[id] == 0 or Blocks.family_of(id) != "water":
		return false
	# Water above: this block is full (Beta's BlockFluids), no surface in it.
	var above := world.get_block(Vector3i(eye.floor()) + Vector3i.UP)
	if Blocks.water_table[above] == 1:
		return true
	var level := Blocks.liquid_level_table[id]
	var surface := floorf(eye.y) + (1.0 if level == 0 or level >= 8 else 1.0 - (level + 1) / 9.0)
	return eye.y < surface - 1.0 / 9.0


## Pushed away from a hit (mobs, arrows), like the classic knockback.
func knockback(from: Vector3) -> void:
	var direction := Vector2(_x - from.x, _z - from.z)
	if direction.length_squared() < 1e-6:
		direction = Vector2(randf() - 0.5, randf() - 0.5)
	direction = direction.normalized() * 0.4
	velocity.x = velocity.x * 0.5 + direction.x
	velocity.z = velocity.z * 0.5 + direction.y
	velocity.y = minf(velocity.y * 0.5 + 0.4, 0.4)


func heal(amount: int) -> void:
	if not dead:
		health = mini(health + amount, MAX_HEALTH)


## Back to life at `position` with full health (death screen).
func respawn(position: Vector3) -> void:
	wake_up()
	fire_ticks = 0
	dead = false
	death_ticks = 0
	health = MAX_HEALTH
	hurt_ticks = 0
	_invulnerable = 0
	flying = false
	global_position = position # picked up as a teleport


func _die() -> void:
	Stats.add("deaths")
	alive_ticks = 0
	stuck_arrows = 0
	heal_pending = 0
	poison = 0
	_heal_fast = false
	Sounds.play("damage/hurt", null, 1.0, 0.7)
	dead = true
	death_ticks = 0
	velocity = Vector3.ZERO
	wake_up()
	# The classic game drops everything around the player (unless the
	# keepInventory game rule is on).
	if world == null or not world.keep_inventory:
		if world and carrying():
			# The chest or furnace in its hands falls apart: itself and what was in it.
			if world.remote:
				Net.send_drop_carried()
			else:
				BlockInteraction.scatter_carried(world, global_position + Vector3(0, 1.0, 0), carried.family, carried.entity)
			put_carried()
		if world:
			var center := global_position + Vector3(0, 1.0, 0)
			for container: Inventory in [inventory, armor]:
				for slot in container.size():
					if container.count_at(slot) > 0:
						world.items.scatter(center, container.id_at(slot), container.count_at(slot), container.damage_at(slot))
		inventory.clear()
		armor.clear()
	died.emit()


func _update_health() -> void:
	if _y < VOID_Y:
		damage(4, true)
	_update_air()
	if world and on_ground and not flying:
		RedstoneComponents.step_on(world, Vector3i(floori(_x), floori(_y + 0.01), floori(_z)))
		RedstoneOre.touch(world, Vector3i(floori(_x), floori(_y - 0.1), floori(_z)))


## Asleep: after SLEEP_TICKS the night is skipped to the morning (06:00
## of the next day) and the player wakes up; getting hurt, the bed
## disappearing or the day coming wakes up early.
func _tick_sleep() -> void:
	sleep_ticks += 1
	if not Blocks.family_of(world.get_block(_bed)).begins_with("bed_"):
		wake_up()
		return
	if world.remote:
		# A network game's client: the host passes the night (when everyone
		# sleeps); the morning wakes it up.
		if not DayNightCycle.is_night(world.clock.day_time):
			wake_up()
		return
	if sleep_ticks >= SLEEP_TICKS and Net.is_host() and not Net.all_asleep():
		sleep_ticks = SLEEP_TICKS # (waiting for the others)
		return
	if sleep_ticks >= SLEEP_TICKS:
		# A nightmare (single player): a monster comes to the bed, the
		# night goes on.
		if not Net.is_online() and Nightmares.haunt(world, self, _bed):
			wake_up()
			return
		var day_time := world.clock.day_time
		world.clock.add_day_time(WorldClock.TICKS_PER_DAY - fposmod(day_time, WorldClock.TICKS_PER_DAY))
		wake_up()


## Eating (no hunger, like Beta 1.7.3) heals not at once but little by
## little: the food's points come into `heal_pending` and are healed one
## (half a heart) every HEAL_TICKS (a golden apple's every
## HEAL_TICKS_GOLDEN); hits don't stop it, eating more adds to it (no more
## than the health missing). StatusBars shows what is still to come, and
## what the food in hand would heal.
## Rotten flesh heals a little and now and then (ROTTEN_POISON) poisons:
## half a heart lost every POISON_TICKS, POISON_POINTS times (never the
## last one); the hearts are green meanwhile.
const HEAL_TICKS := 10
const HEAL_TICKS_GOLDEN := 2
const ROTTEN_POISON := 0.3
const POISON_TICKS := 25
const POISON_POINTS := 4
var heal_pending := 0
var poison := 0 # points still to lose
var _heal_timer := 0
var _heal_fast := false
var _poison_timer := 0


## What eating `item_id` now would heal (the health missing after what is
## still to come, at most the food's).
func heal_preview(item_id: int) -> int:
	var item := Items.get_type(item_id)
	if item == null or item.food <= 0 or dead:
		return 0
	return clampi(MAX_HEALTH - health - heal_pending, 0, item.heal)


func eat(item_id: int) -> void:
	var item := Items.get_type(item_id)
	if item == null or item.food <= 0:
		return
	heal_pending = mini(heal_pending + item.heal, maxi(MAX_HEALTH - health, 0))
	if item.name == "golden_apple":
		_heal_fast = true
	if _heal_timer <= 0:
		_heal_timer = HEAL_TICKS_GOLDEN if _heal_fast else HEAL_TICKS
	if item.name == "rotten_flesh" and randf() < ROTTEN_POISON:
		if poison == 0:
			message.emit(Lang.t("You feel sick"))
		poison = POISON_POINTS
		_poison_timer = POISON_TICKS


## The healing still to come and the poison, one point at a time.
func _tick_healing() -> void:
	if heal_pending > 0:
		_heal_timer -= 1
		if _heal_timer <= 0:
			if health < MAX_HEALTH:
				heal(1)
				healed.emit()
				Sounds.play("random/pop", null, 0.12, randf_range(1.6, 1.9))
			heal_pending -= 1
			_heal_timer = HEAL_TICKS_GOLDEN if _heal_fast else HEAL_TICKS
			if heal_pending <= 0:
				_heal_fast = false
	if poison > 0:
		_poison_timer -= 1
		if _poison_timer <= 0:
			poison -= 1
			_poison_timer = POISON_TICKS
			if health > 1 and not is_creative():
				health -= 1
				hurt_ticks = maxi(hurt_ticks, 4) # (the hearts blink)


## In survival a view stuck inside a solid block (the head in a wall, the
## camera pushed into one) sees nothing through it: the block's side picture
## fills the view, darkened (the classic game's in-wall overlay). Creative
## flies through blocks as before.
func _show_in_wall() -> void:
	var id := Blocks.AIR
	if world and camera and not is_creative() and not dead:
		id = world.get_block(Vector3i(camera.global_position.floor()))
	if id == Blocks.AIR or not Blocks.is_opaque(id):
		_in_wall_view.visible = false
		return
	if id != _in_wall_block:
		_in_wall_block = id
		var tile := Blocks.face_tiles[id * 6 + 2]
		var image := BlockMaterials.tiles().get_layer_data(tile)
		if image.is_compressed():
			image.decompress()
		_in_wall_view.texture = ImageTexture.create_from_image(image)
	_in_wall_view.visible = true


## Half a heart healed (StatusBars: that heart flashes).
signal healed


## Whether eating makes sense now: only when health is missing beyond what
## is still being healed (golden apples always).
func can_eat(item_id: int) -> bool:
	var item := Items.get_type(item_id)
	if item == null or item.food <= 0:
		return false
	return is_creative() or item.name == "golden_apple" or health + heal_pending < MAX_HEALTH


## Fall damage like the classic game: distance fallen since last standing,
## minus 3 blocks, when landing. Water and flying reset it.
## Falling into water: water a block deep (the bottom right under it)
## takes half the fall's damage, deeper water none.
var _fall_wet := false


func _track_fall() -> void:
	if in_water and not _fall_wet and not flying and _fall_distance > SAFE_FALL and world:
		_fall_wet = true
		# The whole water column it fell into (a fast fall is already under
		# the surface when the water is first touched): up to the top, down
		# to the bottom.
		var cell := Vector3i(floori(_x), floori(_y + 0.4), floori(_z))
		for k in 4:
			if Blocks.water_table[world.get_block(cell + Vector3i.UP)] == 1:
				cell += Vector3i.UP
		var depth := 0
		while depth < 3 and Blocks.water_table[world.get_block(cell + Vector3i(0, -depth, 0))] == 1:
			depth += 1
		if depth <= 1:
			var harm := ceili((_fall_distance - SAFE_FALL) / 2.0)
			damage(harm)
			Sounds.play("damage/fallbig" if harm > 4 else "damage/fallsmall", Vector3(_x, _y, _z), 1.0, 1.0)
	_fall_wet = in_water
	if flying or in_water or in_lava:
		_fall_distance = 0.0
		return
	var dropped := _prev.y - _y
	if dropped > 0.0:
		_fall_distance += dropped
	if on_ground:
		if _fall_distance > SAFE_FALL:
			var harm := ceili(_fall_distance - SAFE_FALL)
			damage(harm)
			# Beta: a thud by the height (when the files are there).
			Sounds.play("damage/fallbig" if harm > 4 else "damage/fallsmall", Vector3(_x, _y, _z), 1.0, 1.0)
		if _fall_distance > 0.75 and world:
			# Landing on farmland tramples it.
			FarmBehavior.trample(world, Vector3i(floori(_x), floori(_y - 0.1), floori(_z)))
		_fall_distance = 0.0
