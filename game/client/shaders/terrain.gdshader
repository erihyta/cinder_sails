shader_type spatial;
// Island ground, chosen by height and slope with noisy borders.
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform sampler2D ground_tex : filter_linear_mipmap_anisotropic, repeat_enable; // r sand, g grass, b rock
varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}

void fragment() {
	vec3 n = normalize(wn);
	vec4 big = texture(sea_tex, wp.xz / 96.0);
	vec4 mid = texture(sea_tex, wp.xz / 31.0);
	vec4 g1 = texture(ground_tex, wp.xz / 11.0);
	float grass_far = texture(ground_tex, wp.zx / 37.0).g;
	// Cliffs are painted from the side so strata run level.
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float rock = texture(ground_tex, wp.zy / 13.0).b * w.x + texture(ground_tex, wp.xy / 13.0).b * w.z + texture(ground_tex, wp.xz / 13.0).b * w.y;

	float edge = (mid.b - 0.5) * 1.1 + (g1.g - 0.5) * 0.7;
	vec3 sand = mix(vec3(0.70, 0.55, 0.32), vec3(0.86, 0.73, 0.47), g1.r * 0.7 + mid.b * 0.4);
	float wet = 1.0 - smoothstep(0.25, 0.95, wp.y + (mid.b - 0.5) * 0.5);
	sand *= mix(1.0, 0.62, wet);
	vec3 grass = mix(vec3(0.085, 0.19, 0.035), vec3(0.27, 0.40, 0.085), clamp(g1.g * 0.75 + (grass_far - 0.4) * 0.5, 0.0, 1.0));
	grass = mix(grass, vec3(0.42, 0.40, 0.13), smoothstep(0.62, 0.92, big.b) * 0.55); // dry meadow
	grass = mix(grass, vec3(0.045, 0.13, 0.045), smoothstep(5.0, 15.0, wp.y) * 0.55);  // darker uphill
	vec3 stone = mix(vec3(0.13, 0.115, 0.105), vec3(0.47, 0.43, 0.38), rock);

	vec3 col = mix(sand, grass, smoothstep(1.55, 1.95, wp.y + edge));
	float steep = 1.0 - n.y + (rock - 0.5) * 0.18 + smoothstep(15.0, 24.0, wp.y) * 0.16;
	col = mix(col, stone, smoothstep(0.20, 0.29, steep) * smoothstep(0.3, 1.3, wp.y));
	col *= mix(0.88, 1.10, big.b);
	ALBEDO = col * cloud_light(wp.xz);
	ROUGHNESS = mix(0.95, 0.35, wet * 0.8);
	SPECULAR = 0.25;
}
