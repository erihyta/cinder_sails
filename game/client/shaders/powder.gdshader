shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// A wind-carried bank of powder smoke. Each quad has its own age, noise
// offset and flash intensity. A separate fast plume is used on water hits.
#include "clouds.gdshaderinc"
uniform vec3 tint = vec3(1.0);
varying vec4 data;
varying vec2 wp;

void vertex() {
	data = INSTANCE_CUSTOM;
	wp = MODEL_MATRIX[3].xz;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 w = MODEL_MATRIX[3].xyz + INV_VIEW_MATRIX[0].xyz * VERTEX.x * size.x
		+ INV_VIEW_MATRIX[1].xyz * VERTEX.y * size.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
}

void fragment() {
	float age = data.x;
	vec2 uv = UV - 0.5;
	vec2 drift = vec2(data.y, age * 0.14);
	float billow = texture(sea_tex, uv * 0.46 + drift).b;
	float fine = texture(sea_tex, uv * 1.37 - drift).b;
	float radius = length(uv) * 2.0;
	float soot = max(0.0, -data.w);
	float mist = max(0.0, data.w);
	float wisps = texture(sea_tex, uv * 2.6 + drift * 1.7).b;
	float r = radius + (0.5 - wisps) * (0.23 + 0.35 * mist);
	float body = 1.0 - smoothstep(0.28, 1.03, r + (0.5 - billow) * 0.89 + (0.5 - fine) * 0.51);
	float hot = data.z * (1.0 - smoothstep(0.0, 0.84, r));
	float light = clamp(0.61 - uv.y * 0.94 + (billow - 0.5) * 1.25 - r * 0.23, 0.0, 1.0);
	vec3 shade = mix(vec3(0.052, 0.039, 0.036), vec3(0.64, 0.55, 0.46), light);
	shade = mix(shade, vec3(0.58, 0.81, 0.87) + fine * 0.26, mist);
	shade = mix(shade, vec3(0.026, 0.021, 0.023) * (0.64 + light), soot);
	ALBEDO = shade * tint * cloud_light(wp) + vec3(4.6, 0.74, 0.11) * hot;
	ALPHA = body * (1.0 - smoothstep(0.13, 1.0, age)) * (0.62 + 0.37 * fine) * (1.0 - 0.41 * soot - 0.26 * mist)
		* (1.0 - smoothstep(0.78, 1.0, radius));
}
