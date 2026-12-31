// Gerstner waves shared by every shader that touches the water. client/ocean.gd
// evaluates the same sum on the CPU so ships ride the waves they are drawn on.
// xy = direction, z = wavelength, w = amplitude
global uniform float sea_time;
global uniform float sea_state; // 0 flat .. 1 normal .. 1.7 storm
uniform vec2 sea_focus = vec2(0.0); // short waves fade with distance from here

uniform sampler2D seabed : filter_linear, repeat_disable; // metres, negative = deep
uniform float map_size = 1600.0;

const int WAVES = 5;
const vec4 WAVE[WAVES] = {
	vec4(0.80, 0.60, 74.0, 0.62),
	vec4(0.98, 0.17, 47.0, 0.40),
	vec4(0.45, 0.89, 31.0, 0.27),
	vec4(0.99, -0.12, 19.0, 0.15),
	vec4(0.20, 0.98, 13.0, 0.09)
};

// Returns displacement; writes the slope (dh/dx, dh/dz).
vec3 sea_wave(vec2 p, float amount, out vec2 slope) {
	vec3 d = vec3(0.0);
	slope = vec2(0.0);
	float dist = distance(p, sea_focus);
	for (int i = 0; i < WAVES; i++) {
		vec4 w = WAVE[i];
		float k = 6.2831853 / w.z;
		// Each wave dies out before the mesh gets too coarse to hold it.
		float a = w.w * sea_state * amount * (1.0 - smoothstep(w.z * 6.0, w.z * 12.0, dist));
		float ph = k * dot(w.xy, p) - sqrt(9.81 * k) * sea_time * 0.8;
		float s = sin(ph);
		float c = cos(ph);
		d.y += a * s;
		d.xz += w.xy * c * a * 0.85;
		slope += w.xy * k * a * c;
	}
	return d;
}

float seabed_at(vec2 p) {
	return textureLod(seabed, p / map_size + 0.5, 0.0).r;
}

// Waves flatten over the shallows.
float shoal(vec2 p) {
	return mix(0.35, 1.0, smoothstep(0.0, -9.0, seabed_at(p)));
}

// Height of the drawn surface straight above p. Waves also push water sideways,
// so first find the point that ends up at p.
float sea_height(vec2 p) {
	vec2 slope;
	vec3 d = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		vec2 q = p - d.xz;
		d = sea_wave(q, shoal(q), slope);
	}
	return d.y;
}

// View-space position for foam lying on the water at world p: exactly on the
// surface, then nudged towards the camera so mesh facets never cut through it.
vec3 on_water(vec2 p, mat4 view) {
	vec3 v = (view * vec4(p.x, sea_height(p) + 0.03, p.y, 1.0)).xyz;
	return v * (1.0 - 0.35 / max(length(v), 1.0));
}
