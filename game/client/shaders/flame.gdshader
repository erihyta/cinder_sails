shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
#include "clouds.gdshaderinc"
global uniform float sea_time;
varying vec2 params;

void vertex() {
	params = INSTANCE_CUSTOM.xy;
	vec3 w = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	// Face the camera but anchor at the deck or waterline, even at steep zoom.
	w += size * (INV_VIEW_MATRIX[0].xyz * VERTEX.x
		+ INV_VIEW_MATRIX[1].xyz * (VERTEX.y + 0.23) + vec3(0.0, 0.12, 0.0));
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
}
void fragment() {
	vec2 q = UV - vec2(0.5, 0.64);
	vec2 advect = vec2(params.x, sea_time * 0.44 + params.x * 6.1);
	float swirl = texture(sea_tex, UV * 0.45 + advect).b;
	float lace = texture(sea_tex, UV * vec2(1.3, 0.81) + advect * 1.43 + swirl * 0.15).b;
	float tip = 1.0 - UV.y;
	q.x += (swirl - 0.5) * 0.46 * tip;
	float r = length(q * vec2(2.05 + tip * 0.82, 1.76));
	float wisps = texture(sea_tex, UV * vec2(2.6, 1.68) + advect * 2.1 + lace * 0.17).b;
	float fire = 0.79 - r + (swirl - 0.53) * 1.05 + (lace - 0.5) * 0.93 + (wisps - 0.5) * 0.55 - params.y * 0.69;
	vec3 ember = mix(vec3(0.24, 0.018, 0.002), vec3(2.32, 0.24, 0.008), smoothstep(0.08, 0.47, fire));
	ALBEDO = ember + vec3(3.6, 2.1, 0.28) * smoothstep(0.48, 1.04, fire);
	ALPHA = smoothstep(-0.13, 0.31, fire) * (1.0 - smoothstep(0.57, 1.0, params.y))
		* (1.0 - smoothstep(0.78, 1.0, length(UV - 0.5) * 2.0));
}
