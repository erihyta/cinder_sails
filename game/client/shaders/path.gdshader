shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// The flight path of one cannonball, as a ribbon that always faces the camera.
// Same curve as SimWorld._move_shots. VERTEX.x = 0..1 along it, VERTEX.y = -1..1 across;
// the instance origin is the muzzle, INSTANCE_CUSTOM = (direction, distance, muzzle height,
// share of the flight before it hits something), COLOR = paint.
global uniform float sea_time;
uniform float arc = 0.06; // SimWorld.BALL_ARC
uniform float width = 0.2;
varying float metres;
varying float along;

vec3 ball(vec3 from, vec4 shot, float t) {
	float h = shot.z * (1.0 - t) + 4.0 * arc * shot.y * t * (1.0 - t);
	return vec3(from.x + cos(shot.x) * shot.y * t, h, from.z + sin(shot.x) * shot.y * t);
}

void vertex() {
	vec3 from = MODEL_MATRIX[3].xyz;
	float t = VERTEX.x * INSTANCE_CUSTOM.w;
	vec3 a = (VIEW_MATRIX * vec4(ball(from, INSTANCE_CUSTOM, t), 1.0)).xyz;
	vec3 b = (VIEW_MATRIX * vec4(ball(from, INSTANCE_CUSTOM, t + 0.01), 1.0)).xyz;
	along = VERTEX.x;
	metres = t * INSTANCE_CUSTOM.y;
	VERTEX = a + normalize(cross(b - a, a)) * VERTEX.y * width;
}

void fragment() {
	float dash = smoothstep(0.30, 0.42, abs(fract(metres / 3.4 - sea_time * 1.6) - 0.5) + 0.12);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * mix(0.35, 1.0, dash) * smoothstep(0.0, 0.06, along);
}
