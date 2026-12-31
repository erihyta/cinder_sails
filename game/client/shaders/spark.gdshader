shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
varying float heat;

void vertex() {
	vec3 velocity = INSTANCE_CUSTOM.xyz;
	float t = INSTANCE_CUSTOM.w;
	float age = COLOR.g / (0.28 + 0.36 * COLOR.r);
	// Project a short exposure of the ballistic path, then widen in screen space.
	float at = max(0.0, t - UV.x * min(t, 0.113));
	vec3 p = MODEL_MATRIX[3].xyz + velocity * at - vec3(0.0, 14.0 * at * at, 0.0);
	vec3 v = velocity - vec3(0.0, 28.0 * at, 0.0);
	vec3 edge = normalize(cross(v, CAMERA_POSITION_WORLD - p));
	p += edge * VERTEX.y * (0.21 + 0.19 * COLOR.r);
	heat = (1.0 - smoothstep(0.24, 1.0, age)) * smoothstep(-0.1, 0.34, p.y);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float glow = 1.0 - abs(2.0 * UV.y - 1.0);
	float core = pow(glow, 5.0) * (1.0 - UV.x);
	ALBEDO = vec3(2.7, 0.42, 0.022) * glow + vec3(12.0, 6.2, 1.06) * core;
	ALPHA = heat * (1.0 - UV.x) * smoothstep(0.0, 0.08, UV.x);
}
