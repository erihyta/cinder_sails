shader_type spatial;
render_mode cull_disabled;
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 shade : source_color;
uniform vec3 tips : source_color;
uniform vec3 bark : source_color;
varying vec3 wp;
varying vec3 crown_normal;
varying float height;
varying float warmth;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	height = smoothstep(1.5, 7.3, VERTEX.y);
	warmth = smoothstep(0.55, 0.77, textureLod(sea_tex, base.xz / 159.0, 2.0).b);
	float gust = sin(dot(base.xz, vec2(0.17, 0.08)) + sea_time * 1.63);
	float ripple = sin(dot(wp, vec3(2.1, 0.7, 1.2)) + sea_time * 4.1);
	VERTEX.xz += vec2(0.8, 0.46) * height * (0.16 * gust + 0.045 * ripple);
	crown_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 col = bark;
	float light = cloud_light(wp.xz);
	if (UV.x >= 0.0) {
		vec4 sprig = texture(leaves, UV, -0.45);
		// Keep thin twigs from dissolving as the camera pulls out.
		if (sprig.a < mix(0.29, 0.12, smoothstep(45.0, 170.0, length(VERTEX)))) discard;
		float tone = clamp(0.55 * height + dot(sprig.rgb, vec3(0.3, 1.1, 0.1)) - 0.12, 0.0, 1.0);
		col = mix(shade, tips, tone);
		col = mix(col, col * vec3(2.15, 0.68, 0.44), warmth);
		col *= 0.61 + 0.46 * height;
		NORMAL = normalize(mat3(VIEW_MATRIX) * crown_normal);
		BACKLIGHT = col * light * 0.36;
	} else {
		col *= 0.64 + 0.56 * height;
	}
	ALBEDO = col * COLOR.rgb * light;
	ROUGHNESS = 0.96;
	SPECULAR = 0.12;
}
