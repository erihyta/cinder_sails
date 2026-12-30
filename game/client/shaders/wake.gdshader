shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Water behind a ship. UV.x = age 0..1, UV.y = across 0..1, COLOR.a = strength.
// White lace on top of pale, aerated water that lingers after the foam has gone.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
uniform vec3 foam_color : source_color = vec3(0.92, 0.98, 0.98);
uniform vec3 air_color : source_color = vec3(0.10, 0.52, 0.56);
uniform vec3 tint = vec3(1.0);
varying vec2 wp;

void vertex() {
	vec2 s;
	vec3 d = sea_wave(VERTEX.xz, 1.0, s);
	wp = VERTEX.xz;
	VERTEX.y = d.y + 0.20;
}

void fragment() {
	float lace = texture(sea_tex, wp / 11.0).r * 0.6 + texture(sea_tex, wp.yx / 5.3 + sea_time * 0.01).r * 0.4;
	float across = abs(UV.y - 0.5) * 2.0;
	float age = UV.x;
	float arms = smoothstep(0.58, 0.86, across) * (1.0 - smoothstep(0.90, 1.0, across)) * (1.0 - age);
	float churn = (1.0 - smoothstep(0.10, 0.55, across)) * (1.0 - smoothstep(0.0, 0.85, age));
	float body = min(1.0, max(arms, churn) * COLOR.a * 1.25);
	float foam = smoothstep(1.02 - body * 0.95, 1.14 - body * 0.75, lace) * smoothstep(0.0, 0.15, body);
	float air = (1.0 - smoothstep(0.15, 0.95, across)) * (1.0 - age) * (1.0 - age) * COLOR.a * 0.55;
	ALBEDO = mix(air_color, foam_color, foam) * tint * cloud_light(wp);
	ALPHA = max(foam * 0.92 * (1.0 - age * age), air);
}
