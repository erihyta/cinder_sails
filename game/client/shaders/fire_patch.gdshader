shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Burning oil on the water. Drawn by us and not only by the effects pack, because a patch
// that hurts must be visible in every build. UV = whole patch, heat = 0 out .. 1 full.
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
	float slow = texture(sea_tex, q * 0.9 + vec2(seed, sea_time * 0.035)).r;
	float fast = texture(sea_tex, q * 2.3 + vec2(-sea_time * 0.10, seed + sea_time * 0.13)).r;
	float flame = slow * 0.55 + fast * 0.65;
	float rag = r + (slow - 0.5) * 0.22; // a ragged edge, close to the true radius
	float body = 1.0 - smoothstep(0.86, 1.0, rag);
	float rim = smoothstep(0.74, 0.90, rag) * body;
	float hot = clamp(flame * 1.1 + rim * 0.45 - 0.25, 0.0, 1.0);
	vec3 c = mix(vec3(0.35, 0.03, 0.0), vec3(1.0, 0.24, 0.02), smoothstep(0.1, 0.5, hot));
	ALBEDO = mix(c, vec3(1.0, 0.78, 0.25), smoothstep(0.5, 0.9, hot)) * 1.25;
	ALPHA = body * mix(0.45, 0.95, hot) * heat;
}
