shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// UV.x = 0/1 stern, 2/3 bow. Odd rows interpolate up to the current ship.
// Each completed row retains its own world origin, right vector, time and speed.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"
uniform vec3 foam_color : source_color = vec3(0.92, 0.98, 0.98);
uniform vec3 air_color : source_color = vec3(0.21, 0.72, 0.72);
uniform vec3 tint = vec3(1.0);
instance uniform vec4 heads = vec4(0.0); // bow XZ, stern XZ
instance uniform vec3 launch = vec3(0.0); // right XZ, speed / 11
instance uniform float beam = 4.0;
uniform float life = 6.0;
varying vec2 wp;
varying float age;
varying float power;
varying flat float bow;

void vertex() {
	bow = step(1.5, UV.x);
	bool live = UV.x - 2.0 * bow > 0.5 && launch.z > 0.05;
	float secs = live ? 0.0 : clamp(sea_time - CUSTOM0.z, 0.0, life);
	vec2 right = live ? launch.xy : CUSTOM0.xy;
	age = secs / life;
	power = live ? launch.z : CUSTOM0.w;
	vec2 origin = live ? mix(heads.zw, heads.xy, bow) : VERTEX.xz;
	// Only spread sideways from the original course after release.
	float span = mix(beam * 0.53 + secs * (0.28 + 1.20 * power),
			beam * 0.60 + secs * (0.25 + 3.35 * power), bow);
	wp = origin + right * (UV.y * 2.0 - 1.0) * span;
	VERTEX = on_water(wp, VIEW_MATRIX);
}

void fragment() {
	vec3 swell = texture(sea_tex, wp / 19.0 + sea_time * 0.012).rgb;
	vec3 boil = texture(sea_tex, wp.yx / 7.8 + swell.bg * 0.19 - sea_time * 0.018).rgb;
	float bubbles = texture(sea_tex, wp / 3.1 + boil.gb * 0.11).r;
	float lace = boil.r * 0.42 + swell.r * 0.24 + bubbles * 0.34;
	float across = abs(UV.y * 2.0 - 1.0);
	float x = across * mix(0.41, 1.0, bow) + (swell.b - 0.5) * 0.18 + (boil.b - 0.5) * 0.12;
	float speed = min(1.0, power);
	float fade = 1.0 - smoothstep(0.02, 0.94, age);
	// Broken diagonal crests spread from the bow shoulders. The narrow,
	// bubble-rich keel trail decays sooner than the outer waves.
	float phase = age * 33.0 - x * 12.0 + swell.b * 2.0;
	float ridges = 0.5 + 0.5 * sin(phase);
	float arm = 1.0 - smoothstep(0.015, 0.18, abs(x - 0.78 + ridges * 0.10));
	float waves = smoothstep(0.28, 0.65, x) * (1.0 - smoothstep(0.70, 0.94, x)) * ridges;
	float keel = 1.0 - smoothstep(0.06, 0.37, x);
	float twin = 1.0 - smoothstep(0.0, 0.14, abs(x - 0.21 - 0.06 * sin(phase)));
	float center = max(keel * 0.77, twin * 0.92) * (1.0 - smoothstep(0.05, 0.82, age));
	float edges = arm * (0.51 + 0.26 * ridges) + waves * 0.35;
	// Fade in across the last part of the hull's lip so there is no hard
	// leading edge when the two paths separate under full rudder.
	float release = smoothstep(0.0, beam * 0.45, age * life * power * 11.0);
	float body = mix(center, edges * release, bow) * speed * fade;
	float white = smoothstep(0.80, 1.18, lace + body * 0.63) * smoothstep(0.0, 0.32, body);
	float air = mix(0.13 + 0.43 * keel, (0.40 * arm + 0.32 * waves) * release, bow)
			* speed * fade * (0.30 + swell.b + 0.29 * bubbles);
	float feather = 1.0 - smoothstep(0.76, 0.98, across);
	ALBEDO = mix(air_color * (0.38 + boil.r * 0.63), foam_color, white) * tint * cloud_light(wp);
	// The bow already fades in above. Soften the stern strip's leading edge
	// under the hull, including both white foam and aerated water.
	ALPHA = max(white * 0.91, air) * feather * mix(release, 1.0, bow);
}
