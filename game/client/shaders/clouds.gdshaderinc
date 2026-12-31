// Drifting cloud shadows and the night factor, shared by water, land and ships.
// client/atmosphere.gd sets these on every material it knows about.
uniform sampler2D sea_tex : filter_linear_mipmap, repeat_enable; // r foam, g bubbles, b clouds, a caustics
uniform vec4 clouds = vec4(0.0, 0.0, 0.4, 0.35); // offset xy, coverage, darkness
uniform float night = 0.0;

// 1 in the sun, less under a cloud.
float cloud_light(vec2 p) {
	float n = textureLod(sea_tex, p / 522.0 + clouds.xy, 1.0).b * 0.68 + textureLod(sea_tex, p / 232.0 + clouds.xy * 1.6, 1.0).b * 0.32;
	return 1.0 - smoothstep(-0.10, 0.14, n - (1.0 - clouds.z)) * clouds.w;
}
