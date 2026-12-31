shader_type spatial;
render_mode cull_disabled;
void vertex() {
	VERTEX.x += VERTEX.z * 0.42;
	VERTEX.z *= 0.82 + VERTEX.x * 0.66;
	VERTEX *= 1.0 - smoothstep(0.65, 1.0, COLOR.g);
}
void fragment() {
	ALBEDO = mix(vec3(0.035, 0.012, 0.006), vec3(0.53, 0.27, 0.076), COLOR.r);
	EMISSION = vec3(0.74, 0.13, 0.008) * (1.0 - smoothstep(0.0, 0.29, COLOR.g));
	ROUGHNESS = 0.92;
}
