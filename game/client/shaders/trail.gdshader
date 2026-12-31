shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform vec3 tint = vec3(1.0);
varying vec2 sample_at;
varying float tail;

void vertex() {
	// Distance along the interpolated shot, total distance, arc and muzzle height.
	vec4 curve = INSTANCE_CUSTOM;
	float span = mix(23.0, 39.0, COLOR.r);
	float x = curve.x - UV.x * min(span, curve.x);
	float t = x / curve.y;
	tail = (curve.x - x) / span;
	vec3 pos = vec3(x, t * (4.0 * curve.z * (1.0 - t) - curve.w), 0.0);
	vec3 tangent = vec3(1.0, (4.0 * curve.z * (1.0 - 2.0 * t) - curve.w) / curve.y, 0.0);
	vec3 w = (MODEL_MATRIX * vec4(pos, 1.0)).xyz;
	vec3 ray = CAMERA_POSITION_WORLD - w;
	vec3 across = normalize(cross(mat3(MODEL_MATRIX) * tangent, ray));
	float spread = 0.63 + 1.64 * tail + COLOR.b * 1.1 + COLOR.r;
	w += across * VERTEX.y * spread;
	w.y += tail * tail * 0.5 + COLOR.b * 0.75;
	sample_at = vec2(x * 0.19, UV.y * 0.43 + COLOR.g);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
}

void fragment() {
	float n = texture(sea_tex, sample_at + vec2(0.0, sea_time * 0.11)).b;
	float speck = texture(sea_tex, sample_at * 3.6).b;
	float r = abs(UV.y - 0.5) * 2.0 + (0.49 - speck) * 0.71;
	float smoke = 1.0 - smoothstep(0.04, 0.94, r + (0.52 - n) * 0.83);
	float hot = COLOR.r * (1.0 - smoothstep(0.01, 0.33, tail + r * 0.23)) * (1.0 - COLOR.b);
	ALBEDO = mix(vec3(0.22, 0.175, 0.14), vec3(0.86, 0.79, 0.65), n) * tint
		+ vec3(8.0, 2.4, 0.27) * hot * (0.55 + n);
	ALPHA = smoke * (0.44 + speck) * (0.26 + 0.72 * hot) * (1.0 - smoothstep(0.05, 1.0, tail))
		* (1.0 - COLOR.b) * (1.0 - smoothstep(0.85, 1.0, UV.x))
		* (1.0 - smoothstep(0.76, 1.0, abs(UV.y - 0.5) * 2.0));
}
