class_name BlobShadow
extends MeshInstance3D
## Beta's round shadow (Render.renderShadow) under things in the world:
## misc/shadow.png laid on the tops of the solid blocks under each spot,
## fainter the higher the thing floats over them, the darker the place and
## the farther the camera (gone at FADE_DISTANCE blocks); with Fancy
## graphics only. One mesh holds any number of spots (all the dropped items
## at once); it is made again only when it would look different.

const FADE_DISTANCE := 16.0

static var _material: ShaderMaterial
var _key := []


func _init() -> void:
	top_level = true # (laid on the world, not turned with what casts it)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = ImmediateMesh.new()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/entity_shadow.gdshader")
		_material.set_shader_parameter("shadow_texture", TexturePacks.load_texture("res://assets/textures/misc/shadow.png"))


## How strong a shadow is seen from the camera at `at` (0: not drawn).
static func opacity_at(at: Vector3, camera: Camera3D) -> float:
	if camera == null or Blocks.is_fast_graphics():
		return 0.0
	return 1.0 - camera.global_position.distance_squared_to(at) / (FADE_DISTANCE * FADE_DISTANCE)


## Lays the shadows: `spots` = [[feet position, size (half width)], ...].
func lay(world: VoxelWorld, spots: Array) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var shown := []
	for spot: Array in spots:
		var opacity := opacity_at(spot[0], camera)
		if opacity > 0.0 and float(spot[1]) > 0.0:
			shown.append([spot[0], spot[1], opacity])
	visible = not shown.is_empty() and world != null
	if not visible:
		_key = []
		return
	global_transform = Transform3D.IDENTITY
	# Made again only when it would look different: something moved, the
	# camera's distance changed it a little, or a second passed (blocks or
	# light under it).
	var key := [TickLoop.tick_count / 20]
	for spot: Array in shown:
		key.append(spot[0])
		key.append(roundi(float(spot[2]) * 32.0))
	if key == _key:
		return
	_key = key
	var immediate := mesh as ImmediateMesh
	immediate.clear_surfaces()
	var quads := 0
	for spot: Array in shown:
		var at: Vector3 = spot[0]
		var size: float = spot[1]
		var opacity: float = spot[2]
		for bx in range(floori(at.x - size), floori(at.x + size) + 1):
			for by in range(floori(at.y - size), floori(at.y) + 1):
				for bz in range(floori(at.z - size), floori(at.z + size) + 1):
					var below := world.get_block(Vector3i(bx, by - 1, bz))
					if Blocks.is_opaque_table[below] == 0:
						continue # (Beta: on full blocks only)
					var light := world.brightness_at(Vector3(bx + 0.5, by + 0.5, bz + 0.5))
					var alpha := clampf((opacity - (at.y - by) / 2.0) * 0.5 * light, 0.0, 1.0)
					if alpha <= 0.0:
						continue
					if quads == 0:
						immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
					quads += 1
					var y := by + 0.015625
					var corners := [Vector2(bx, bz), Vector2(bx + 1, bz), Vector2(bx + 1, bz + 1), Vector2(bx, bz + 1)]
					for i: int in [0, 1, 2, 0, 2, 3]:
						var corner: Vector2 = corners[i]
						immediate.surface_set_color(Color(1, 1, 1, alpha))
						immediate.surface_set_uv(Vector2((corner.x - at.x) / 2.0 / size + 0.5, (corner.y - at.z) / 2.0 / size + 0.5))
						immediate.surface_add_vertex(Vector3(corner.x, y, corner.y))
	if quads > 0:
		immediate.surface_end()
