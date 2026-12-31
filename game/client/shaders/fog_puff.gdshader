shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;
// One puff of a fog bank, facing the camera. Ours and not the pack's, because fog decides
// who can be shot at. INSTANCE_CUSTOM = random numbers of the puff.
#include "clouds.gdshaderinc"
global uniform float sea_time;
instance uniform float heat = 1.0; // 0 gone .. 1 full; lower while the player is inside
varying float height;
varying vec2 shift;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz) * (0.8 + 0.2 * heat);
	vec3 at = MODEL_MATRIX[3].xyz;
	float t = sea_time * (0.25 + INSTANCE_CUSTOM.x * 0.2) + INSTANCE_CUSTOM.y * 6.28;
	at += vec3(sin(t), 0.35 * sin(t * 1.3), cos(t * 0.9)) * 1.6;
	vec3 w = at + (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * s;
	height = w.y;
	shift = INSTANCE_CUSTOM.zw;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(w, 1.0));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float n = texture(sea_tex, UV * 0.55 + shift + vec2(sea_time * 0.012, 0.0)).b;
	float body = smoothstep(1.0, 0.25, r + (0.5 - n) * 0.7) * smoothstep(1.0, 0.7, r);
	vec3 day = mix(vec3(0.70, 0.77, 0.81), vec3(0.93, 0.95, 0.95), clamp(n * 0.8 + height * 0.05, 0.0, 1.0));
	ALBEDO = mix(day, day * vec3(0.20, 0.25, 0.36), night);
	ALPHA = body * smoothstep(-1.0, 4.0, height) * heat * 0.62;
}
