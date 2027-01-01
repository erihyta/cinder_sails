shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform vec3 tint = vec3(1.0);
uniform float fade_near = 8.0;
uniform float fade_far = 26.0;
varying float opacity;
varying float shade;

void vertex() {
	// One origin per MultiMesh instance keeps both wings fading together.
	vec3 bird = MODEL_MATRIX[3].xyz;
	opacity = smoothstep(fade_near, fade_far, distance(bird, CAMERA_POSITION_WORLD));
	float phase = sea_time + float(INSTANCE_ID) * 1.71;
	float flap = sin(phase * 9.5) * smoothstep(0.1, 0.9, cos(phase * 1.22));
	VERTEX.y += UV2.y * flap * 0.48;
	shade = cloud_light(bird.xz) * (0.61 + 0.045 * flap * UV2.y);
}

void fragment() {
	// Soft skylight only. The harbour beam cannot light up a passing wing.
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * vec3(0.92, 0.98, 1.0) * tint * shade;
	ALPHA = opacity;
}
