// The World Diorama's fog (RadialFog): round the player, not from the
// camera. Drawn over the whole screen after the world; each pixel's place
// in the world comes from the depth buffer, and the fog thickens with its
// distance from the player across the ground (x and z), from fog_begin to
// fog_end. Where nothing was drawn (the sky, a transparent background) it
// leaves the picture as it is.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec3 center;
uniform float fog_begin = 40.0;
uniform float fog_end = 80.0;
uniform vec4 fog_color : source_color = vec4(0.7, 0.8, 1.0, 1.0);

void vertex() {
	// The quad (QuadMesh, 1 x 1) stretched over the screen.
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
	if (depth <= 0.0) {
		discard; // (nothing there: reverse depth, the far plane is 0)
	}
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	float distance = length(world.xz - center.xz);
	float amount = smoothstep(fog_begin, fog_end, distance);
	ALBEDO = fog_color.rgb;
	ALPHA = amount * fog_color.a;
}
