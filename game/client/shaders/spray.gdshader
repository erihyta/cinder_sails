shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;
// Split each billboard into spray and fine airborne droplets.
#include "clouds.gdshaderinc"
varying vec2 seed;
uniform vec3 tint = vec3(1.0);

void vertex() {
	mat4 v = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float s = length(MODEL_MATRIX[0].xyz);
	seed = fract(vec2(0.7183, 0.3418) * float(INSTANCE_ID));
	MODELVIEW_MATRIX = VIEW_MATRIX * v * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float spray = texture(sea_tex, UV * 0.072 + seed).r;
	float grain = texture(sea_tex, UV * 0.21 + seed.yx).g;
	float mist = 1.0 - smoothstep(0.05, 1.0, r);
	float beads = smoothstep(0.65, 0.91, spray * 0.57 + grain * 0.65);
	ALBEDO = vec3(0.88, 0.98, 1.0) * tint;
	ALPHA = mist * (0.16 + beads * 1.1) * COLOR.a;
}
