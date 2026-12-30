shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Broken foam collar where the hull meets the water, streaming aft with speed.
#include "clouds.gdshaderinc"
uniform float strength = 0.5;
uniform float run = 0.0; // metres sailed, so the lace stays put in the water
uniform vec2 half_size = vec2(8.0, 3.0);
uniform vec3 tint = vec3(1.0);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	vec2 m = p * half_size + vec2(run, 0.0);
	float lace = texture(sea_tex, m / 9.0).r * 0.6 + texture(sea_tex, m.yx / 4.1).r * 0.4;
	float r = length(p);
	float ring = 1.0 - smoothstep(0.62, 1.0, r);
	float body = ring * mix(0.45, 1.0, smoothstep(-0.6, 0.9, p.x)) * (0.45 + 0.75 * strength);
	ALBEDO = vec3(0.92, 0.98, 0.98) * tint;
	ALPHA = smoothstep(1.0 - body * 0.85, 1.12 - body * 0.6, lace) * smoothstep(0.0, 0.2, ring) * 0.92;
}
