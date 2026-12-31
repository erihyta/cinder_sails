shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Rings spreading from a splash. INSTANCE_CUSTOM.x = age 0..1
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
uniform vec3 tint = vec3(1.0);
varying float age;
varying vec2 wp;

void vertex() {
	age = INSTANCE_CUSTOM.x;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX = on_water(wp, VIEW_MATRIX);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float lace = texture(sea_tex, wp / 6.0).r;
	float outer = smoothstep(0.16, 0.0, abs(r - 0.90 * sqrt(age) - 0.04));
	float inner = smoothstep(0.10, 0.0, abs(r - 0.55 * sqrt(age))) * 0.7;
	float pool = (1.0 - smoothstep(0.0, 0.42, r)) * (1.0 - smoothstep(0.1, 0.8, age));
	float body = max(max(outer, inner), pool) * (1.0 - age);
	ALBEDO = mix(vec3(0.25, 0.68, 0.70), vec3(0.94, 0.99, 0.99), smoothstep(0.3, 0.8, lace + body * 0.4)) * tint;
	ALPHA = smoothstep(0.75 - body * 0.75, 1.05 - body * 0.6, lace) * smoothstep(0.0, 0.2, body) * 0.9;
}
