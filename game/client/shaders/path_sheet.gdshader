shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// A whole broadside's flight paths as one piece: a sheet stretched over the guns'
// curves. Each entry of the arrays is one gun; between guns everything is blended, so
// a part that cannot fire or that hits something shades into the rest.
// VERTEX.x = 0..1 along the flight, VERTEX.y = -1..1 from the stern gun to the bow gun.
#include "waves.gdshaderinc"
const int MOST = 9; // AimGuide.PATHS
uniform vec4 shot[MOST];  // muzzle x, z, direction, distance
uniform vec4 more[MOST];  // muzzle height, share of the flight before a hit
uniform vec4 paint[MOST];
uniform int count = 2;
uniform int look = 1; // 1 banner, 2 stream, 3 shadow on the water
uniform float arc = 0.06;
uniform float line = 0.3; // metres; follows the zoom
varying vec4 tone;
varying float metres;
varying float left;   // metres to the end of the flight
varying float wide;
varying float across;

vec3 ball(int i, float u) {
	float t = u * more[i].y;
	vec2 p = shot[i].xy + vec2(cos(shot[i].z), sin(shot[i].z)) * shot[i].w * t;
	return vec3(p.x, more[i].x * (1.0 - t) + 4.0 * arc * shot[i].w * t * (1.0 - t), p.y);
}

void vertex() {
	across = VERTEX.y * 0.5 + 0.5;
	float u = VERTEX.x;
	float g = across * float(count - 1);
	int i = clamp(int(floor(g)), 0, count - 2);
	float f = g - float(i);
	vec3 p = mix(ball(i, u), ball(i + 1, u), f);
	vec3 a = ball(0, u);
	vec3 b = ball(count - 1, u);
	vec3 gap = b - a;
	float pad = 0.9; // so the outer balls fly inside the sheet, not on its rim
	p += gap / max(length(gap), 0.1) * VERTEX.y * pad;
	wide = length(gap) + pad * 2.0;
	float far = mix(shot[i].w * more[i].y, shot[i + 1].w * more[i + 1].y, f);
	metres = u * far;
	left = far - metres;
	tone = mix(paint[i], paint[i + 1], f);
	if (look == 3) p.y = max(sea_height(p.xz), seabed_at(p.xz) + 0.3) + 0.05;
	vec3 v = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
	VERTEX = v * (1.0 - 0.5 / max(length(v), 1.0));
}

void fragment() {
	float off = abs(across - 0.5) * 2.0;
	float side = (1.0 - off) * 0.5 * wide;
	float rim = 1.0 - smoothstep(line * 0.4, line * 1.3, side);
	float tip = 1.0 - smoothstep(line * 0.8, line * 2.2, left);
	float start = smoothstep(0.0, 6.0, metres);
	float a;
	if (look == 1) { // chevrons running out to a bright landing edge
		float c = fract((metres + (1.0 - off) * wide * -0.35) / 7.0 - sea_time * 1.1);
		float chevron = smoothstep(0.0, 0.08, c) * (1.0 - smoothstep(0.08, 0.75, c));
		a = max(0.13 + 0.30 * chevron, max(rim * 0.85, tip)) * start;
	} else if (look == 2) { // soft light streaming outwards, no outline
		float lane = across * wide * 1.1;
		float drift = metres * 0.16 - sea_time * 2.6;
		float s = sin(lane * 2.3 + sin(lane * 0.9) * 2.0) * 0.5 + 0.5;
		float pulse = sin(drift + sin(lane * 1.7) * 2.2) * 0.5 + 0.5;
		float body = smoothstep(0.0, 0.45, 1.0 - off);
		a = body * (0.14 + 0.55 * s * pulse * pulse + 0.55 * exp(-left / 3.0)) * start;
	} else { // where the broadside would sweep, lying on the sea
		float wave = fract(metres / 34.0 - sea_time * 0.55);
		float sweep = smoothstep(0.55, 1.0, wave) * (1.0 - smoothstep(0.985, 1.0, wave));
		a = max(0.15 + 0.22 * sweep, max(rim * 0.75, tip)) * start;
		a = max(a, 0.45 * exp(-left / 5.0));
	}
	ALBEDO = tone.rgb;
	ALPHA = clamp(a * tone.a, 0.0, 1.0);
}
