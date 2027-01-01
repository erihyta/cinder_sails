shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"

instance uniform vec2 hull = vec2(15.0, 3.8); // length, beam
instance uniform vec4 motion = vec4(0.0); // drive, impact, sideways slip, visibility
uniform vec3 tint = vec3(1.0);
varying vec2 wp;
varying vec2 local;

// Distance aft of the stem in hull lengths. The bow wave peels off at the
// shoulders, then meets the outer arms of the stern wake at x = -0.36 L.
float front(float aft) {
	float s = max(aft, 0.0);
	return 0.048 + 0.35 * sqrt(s / 0.30) + s * mix(0.32, 0.53, motion.x);
}

void vertex() {
	local = VERTEX.xz / hull;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float aft = 0.475 - local.x;
	float crest = 1.0 - smoothstep(0.0, 0.21, abs(abs(local.y) - front(aft)));
	crest *= smoothstep(-0.04, 0.10, aft) * (1.0 - smoothstep(0.17, 0.82, aft));
	float lift = min(0.8, 0.20 + 0.051 * hull.y) * (motion.x + motion.y * 0.57);
	VERTEX = on_water(wp, VIEW_MATRIX) + VIEW_MATRIX[1].xyz * crest * lift * motion.w;
}

void fragment() {
	float aft = 0.475 - local.x;
	float z = abs(local.y);
	float side = sign(local.y);
	float speed = motion.x;
	float force = speed * (1.0 + 0.37 * side * motion.z);
	// Fixed world samples pass underneath the moving hull, even in a turn.
	vec3 a = texture(sea_tex, wp / 6.3 + sea_time * vec2(0.021, -0.014)).rgb;
	vec3 b = texture(sea_tex, wp.yx / 2.7 + a.bg * 0.09 - sea_time * 0.025).rgb;
	float detail = texture(sea_tex, wp / 1.27 + b.bg * 0.08).r;
	float lace = a.r * 0.3 + b.r * 0.4 + detail * 0.3;
	float noise = (a.b - 0.5) * 0.19 + (b.g - 0.5) * 0.095;
	// Approximate the builder's raked stem, broad waist and narrow transom.
	float waist = 0.405 * sqrt(clamp(aft / 0.36, 0.0, 1.0)) * (1.0 - 0.59 * smoothstep(0.62, 0.98, aft));
	float edge = z - waist;
	float end = max(-aft, aft - 0.96);
	float d = length(vec2(max(0.0, edge), max(0.0, end) * hull.x / hull.y));
	float collar = 1.0 - smoothstep(0.025, 0.125 + 0.10 * speed, d + noise);
	float shoulder = smoothstep(-0.04, 0.05, aft) * (1.0 - smoothstep(0.21, 0.8, aft));
	float ridge = z - front(aft) + noise;
	float bow = 1.0 - smoothstep(0.012, 0.145 + 0.075 * shoulder, abs(ridge));
	float reach = smoothstep(-0.022, 0.04, aft) * (1.0 - smoothstep(0.70, 1.06, aft));
	float wash = (1.0 - smoothstep(-0.18, 0.14, ridge)) * reach;
	float churn = max(collar * (0.18 + 0.50 * force + 0.21 * shoulder * speed),
			bow * reach * (0.64 + 0.23 * shoulder) * (force + motion.y * 0.24));
	float froth = smoothstep(0.76, 1.08, lace + churn * 0.60) * smoothstep(0.0, 0.32, churn);
	float mist = wash * (0.15 + 0.41 * lace) * speed;
	float trough = smoothstep(0.08, 0.17, ridge) * (1.0 - smoothstep(0.17, 0.31, ridge)) * reach * speed;
	float lip = bow * reach * (0.46 + 0.49 * shoulder) * force;
	float white = clamp(froth + 0.26 * lip + detail * 0.12, 0.0, 1.0);
	// The green face is densest just below the breaking white lip.
	vec3 water = mix(vec3(0.014, 0.20, 0.29), vec3(0.31, 0.80, 0.8), a.r * (0.68 + bow * 0.42));
	water *= 1.0 - 0.90 * trough;
	mist = max(mist, trough * 0.38);
	ALBEDO = mix(water, vec3(0.93, 0.99, 1.0), white) * tint * cloud_light(wp);
	ALPHA = min(1.0, max(mist, max(froth * 0.96, lip))) * motion.w
			* (1.0 - smoothstep(1.00, 1.09, aft)) * (1.0 - smoothstep(1.39, 1.55, z));
}
