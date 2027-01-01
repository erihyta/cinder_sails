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
	float speed = min(power, 1.0);
	float span = beam * (1.13 + speed * 0.29) + secs * (0.7 + power * 2.85);
	wp = (live ? head.xy : VERTEX.xz) + right * (UV.y * 2.0 - 1.0) * span;
	VERTEX = on_water(wp, VIEW_MATRIX);
}

void fragment() {
	vec3 swell = texture(sea_tex, wp / 19.0 + sea_time * 0.012).rgb;
	vec3 boil = texture(sea_tex, wp.yx / 7.8 + swell.bg * 0.19 - sea_time * 0.018).rgb;
	float bubbles = texture(sea_tex, wp / 3.1 + boil.gb * 0.11).r;
	float lace = boil.r * 0.42 + swell.r * 0.24 + bubbles * 0.34;
	float across = abs(UV.y * 2.0 - 1.0);
	float x = across + (swell.b - 0.5) * 0.18 + (boil.b - 0.5) * 0.12;
	float speed = min(1.0, power);
	float fade = 1.0 - smoothstep(0.02, 0.94, age);
	// Broken diagonal crests travel out from the two quarters. The narrow,
	// bubble-rich keel trail decays sooner than the outer waves.
	float phase = age * 33.0 - x * 12.0 + swell.b * 2.0;
	float ridges = 0.5 + 0.5 * sin(phase);
	float arm = 1.0 - smoothstep(0.015, 0.18, abs(x - 0.78 + ridges * 0.10));
	float waves = smoothstep(0.28, 0.65, x) * (1.0 - smoothstep(0.70, 0.94, x)) * ridges;
	float keel = 1.0 - smoothstep(0.06, 0.37, x);
	float twin = 1.0 - smoothstep(0.0, 0.14, abs(x - 0.21 - 0.06 * sin(phase)));
	float center = max(keel * 0.77, twin * 0.92) * (1.0 - smoothstep(0.05, 0.82, age));
	float edges = arm * (0.51 + 0.26 * ridges) + waves * 0.35;
	float body = max(center, edges) * speed * fade;
	float white = smoothstep(0.80, 1.18, lace + body * 0.63) * smoothstep(0.0, 0.32, body);
	float air = (0.10 + 0.43 * keel + 0.39 * arm + 0.32 * waves) * speed * fade * (0.30 + swell.b + 0.29 * bubbles);
	float feather = 1.0 - smoothstep(0.76, 0.98, across);
	ALBEDO = mix(air_color * (0.38 + boil.r * 0.63), foam_color, white) * tint * cloud_light(wp);
	ALPHA = max(white * 0.91, air) * feather;
}
