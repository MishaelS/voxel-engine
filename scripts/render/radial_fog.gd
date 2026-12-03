class_name RadialFog
extends MeshInstance3D
## The World Diorama's fog round the player (shaders/radial_fog.gdshader):
## a quad drawn over the whole screen after the world (never culled, last of
## the see-through things) that fogs what is far from `center` across the
## ground. Atmosphere sets it while the diorama is open.

var _material := ShaderMaterial.new()


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mesh = quad
	_material.shader = preload("res://shaders/radial_fog.gdshader")
	_material.render_priority = Material.RENDER_PRIORITY_MAX
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	visible = false


## Where it is clear (the player's place), where the fog starts and where it
## is whole (blocks from there across the ground), and its color.
func set_fog(center: Vector3, begin: float, end: float, color: Color) -> void:
	_material.set_shader_parameter("center", center)
	_material.set_shader_parameter("fog_begin", begin)
	_material.set_shader_parameter("fog_end", maxf(end, begin + 1.0))
	_material.set_shader_parameter("fog_color", color)
