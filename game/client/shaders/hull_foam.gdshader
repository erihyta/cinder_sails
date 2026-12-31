shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Broken foam collar where the hull meets the water, streaming aft with speed.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
// Per ship, so these must be instance uniforms: ship_view.gd sets them on the mesh.
instance uniform float strength = 0.5;
instance uniform float run = 0.0; // metres sailed, so the lace stays put in the water
instance uniform vec2 half_size = vec2(8.0, 3.0);
uniform vec3 tint = vec3(1.0);

void vertex() {
	VERTEX = on_water((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz, VIEW_MATRIX);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	vec2 m = p * half_size + vec2(run, 0.0);
	float lace = texture(sea_tex, m / 9.0 + sea_time * vec2(0.006, 0.011)).r * 0.6 + texture(sea_tex, m.yx / 4.1 - sea_time * vec2(0.021, 0.013)).r * 0.4;
	float r = length(p);
	float ring = 1.0 - smoothstep(0.62, 1.0, r);
	float body = ring * mix(0.45, 1.0, smoothstep(-0.6, 0.9, p.x)) * (0.45 + 0.75 * strength);
	ALBEDO = mix(vec3(0.28, 0.74, 0.75), vec3(0.92, 0.98, 0.98), smoothstep(0.19, 0.66, lace)) * tint;
	ALPHA = smoothstep(0.87 - body * 0.76, 1.13 - body * 0.62, lace) * smoothstep(0.0, 0.2, ring) * 0.92;
}
