shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// A whirlpool: arms of foam winding clockwise into a dark throat. The rim shows how far it
// pulls. UV = whole patch, heat = 0 shut .. 1 open.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
instance uniform float heat = 1.0;
instance uniform float seed = 0.0;
varying vec2 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float y = max(sea_height(wp), seabed_at(wp) + 0.3) + 0.08;
	vec3 v = (VIEW_MATRIX * vec4(wp.x, y, wp.y, 1.0)).xyz;
	VERTEX = v * (1.0 - 0.4 / max(length(v), 1.0));
}

void fragment() {
	vec2 q = UV - 0.5;
	float r = length(q) * 2.0;
	float a = atan(q.y, q.x);
	float wound = a + log(r + 0.05) * 2.2 - sea_time * 1.5; // same phase = same arm
	// Noise in turning polar coordinates; whole repeats, so the seam does not show.
	vec2 polar = vec2(wound / 6.2831853 * 2.0, r * 0.55 + sea_time * 0.05 + seed);
	float n = textureLod(sea_tex, polar, 1.0).r;
	float fine = textureLod(sea_tex, vec2(polar.x * 3.0, r * 1.7 + sea_time * 0.12), 1.0).r;
	float arms = 0.5 + 0.5 * sin(wound * 4.0 + (n - 0.5) * 2.4);
	float foam = smoothstep(0.62, 0.95, arms * 0.62 + fine * 0.62) * smoothstep(0.10, 0.34, r);
	float throat = 1.0 - smoothstep(0.03, 0.50, r);
	float collar = smoothstep(0.10, 0.17, r) * smoothstep(0.30, 0.18, r) * (0.55 + 0.45 * fine);
	float rim = smoothstep(0.86, 0.95, r) * smoothstep(1.0, 0.96, r);
	float body = 1.0 - smoothstep(0.90, 1.0, r);
	float white = clamp(max(foam * (1.0 - throat * 0.5), max(collar, rim * (0.45 + 0.55 * fine))), 0.0, 1.0);
	vec3 water = mix(vec3(0.03, 0.27, 0.36), vec3(0.0, 0.035, 0.07), throat);
	ALBEDO = mix(water, vec3(0.88, 0.97, 0.98), white) * mix(1.0, 0.34, night);
	ALPHA = clamp(max(body * mix(0.38, 0.97, throat), white * max(body, rim)), 0.0, 1.0) * heat;
}
