shader_type spatial;
render_mode cull_disabled;
// Painted solids: buildings, plants, rocks, hulls.
// COLOR.rgb = paint (sRGB); COLOR.a below 0.5 = window or lantern, lit at night.
// UV = plank/stone texture coordinates in metres (0,0 for none); UV2.x = how much the wind moves it.
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform sampler2D ground_tex : filter_linear_mipmap_anisotropic, repeat_enable; // a = planks
uniform float planks = 0.0;
varying vec2 wp;
varying float altitude;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wp = w.xz;
	altitude = w.y;
	float gust = sin(sea_time * 1.7 + wp.x * 0.11 + wp.y * 0.07) * 0.6 + sin(sea_time * 3.9 + wp.x * 0.5) * 0.25;
	if (UV2.y > 0.0) {
		float phase = sea_time + float(INSTANCE_ID) * 1.71;
		VERTEX.y += UV2.y * sin(phase * 9.5) * smoothstep(0.1, 0.9, cos(phase * 1.22)) * 0.48;
	}
	VERTEX.xz += vec2(0.8, 0.5) * gust * UV2.x * 0.22;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float lamp = step(COLOR.a, 0.5);
	if (planks > 0.0) {
		c *= mix(1.0, texture(ground_tex, UV).a * 1.18, planks * (1.0 - lamp));
	} else {
		// A little weathering across painted plaster, foliage and the stone shelves.
		float grain = texture(ground_tex, (wp + vec2(0.27, 0.63) * altitude) / 8.0).g;
		c *= mix(0.76, 1.17, grain);
		c *= mix(vec3(0.42, 0.52, 0.57), vec3(1.0), smoothstep(0.05, 1.3, altitude));
	}
	ALBEDO = c * cloud_light(wp);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	EMISSION = lamp * vec3(1.0, 0.62, 0.24) * (0.024 + night * 3.2);
}
