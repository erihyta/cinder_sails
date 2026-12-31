shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// A patch on the water that does not burn: repair (green) and the foot of a fog bank
// (pale). The rim shows how far it works. UV = whole patch, heat = 0 out .. 1 full.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
instance uniform float heat = 1.0;
instance uniform float seed = 0.0;
instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float rim = 1.0;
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
	float n = texture(sea_tex, q * 1.1 + vec2(seed + sea_time * 0.02, sea_time * 0.03)).b;
	float inside = 1.0 - smoothstep(mix(0.45, 0.92, rim), 1.0, r + (n - 0.5) * 0.35 * (1.0 - rim)); // fog has no hard edge
	inside *= smoothstep(1.0, mix(0.75, 0.99, rim), r);
	float ring = smoothstep(0.80, 0.93, r) * inside;
	float pulse = 0.5 + 0.5 * sin(r * 11.0 - sea_time * 3.0);
	ALBEDO = tint.rgb * mix(1.0, 0.32, night * (1.0 - rim * 0.6)) * (0.8 + 0.4 * n);
	ALPHA = clamp((inside * (0.35 + n * 0.5 + pulse * 0.14 * rim) + ring * 0.55 * rim) * tint.a, 0.0, 1.0) * heat;
}
