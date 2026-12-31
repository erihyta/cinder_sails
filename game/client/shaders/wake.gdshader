shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Water behind a ship. VERTEX.xz = centre line, CUSTOM0 = (right.x, right.z, time
// made, strength), UV.y = across 0..1. UV.x = 1 marks the end tied to the ship, which
// follows the uniforms, so the mesh is only rebuilt when a point is added.
// White lace on top of pale, aerated water that lingers after the foam has gone.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
uniform vec3 foam_color : source_color = vec3(0.92, 0.98, 0.98);
uniform vec3 air_color : source_color = vec3(0.21, 0.72, 0.72);
uniform vec3 tint = vec3(1.0);
instance uniform vec4 head = vec4(0.0); // position, right
instance uniform float head_power = 0.0;
instance uniform float beam = 4.0;
uniform float life = 6.0;
varying vec2 wp;
varying float age;
varying float power;

void vertex() {
	bool live = UV.x > 0.5;
	float secs = live ? 0.0 : clamp(sea_time - CUSTOM0.z, 0.0, life);
	vec2 right = live ? head.zw : CUSTOM0.xy;
	age = secs / life;
	power = live ? head_power : CUSTOM0.w;
	wp = (live ? head.xy : VERTEX.xz) + right * (UV.y * 2.0 - 1.0) * (beam * 0.45 + secs * (1.3 + beam * 0.16));
	VERTEX = on_water(wp, VIEW_MATRIX);
}

void fragment() {
	float lace = texture(sea_tex, wp / 11.0).r * 0.6 + texture(sea_tex, wp.yx / 5.3 + sea_time * 0.01).r * 0.4;
	float swirls = texture(sea_tex, wp.yx / 17.0 + sea_time * 0.016).b;
	float across = abs(UV.y - 0.5) * 2.0;
	float broken = across + (swirls - 0.5) * 0.30;
	float arms = smoothstep(0.39, 0.85, broken) * (1.0 - smoothstep(0.90, 1.0, across)) * (1.0 - age);
	float churn = (1.0 - smoothstep(0.08, 0.64, broken)) * (1.0 - smoothstep(0.0, 0.85, age));
	float body = min(1.0, max(arms, churn) * power * 1.25);
	float foam = smoothstep(0.86 - body * 0.67, 1.14 - body * 0.62, lace) * smoothstep(0.0, 0.15, body);
	float air = (1.0 - smoothstep(0.15, 0.95, across)) * (1.0 - age) * (1.0 - age) * power * (0.42 + swirls * 0.51);
	ALBEDO = mix(air_color, foam_color, foam) * tint * cloud_light(wp);
	ALPHA = max(foam * 0.83 * (1.0 - age * age), air) * (1.0 - smoothstep(0.90, 1.0, across));
}
