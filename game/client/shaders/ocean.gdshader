shader_type spatial;
render_mode specular_schlick_ggx;
// Stylised sea. No depth or screen texture reads and no compute, so phones can run
// it. Depth comes from the baked seabed map instead of the depth buffer.
#include "waves.gdshaderinc"
#include "clouds.gdshaderinc"

uniform sampler2D wave_tex : filter_linear_mipmap_anisotropic, repeat_enable; // rg slope, b height: a baked FFT patch
uniform vec3 deep_color : source_color = vec3(0.016, 0.20, 0.34);
uniform vec3 mid_color : source_color = vec3(0.012, 0.45, 0.54);
uniform vec3 shallow_color : source_color = vec3(0.08, 0.74, 0.65);
uniform vec3 sand_color : source_color = vec3(0.88, 0.80, 0.57);
uniform vec3 crest_color : source_color = vec3(0.018, 0.46, 0.57);
uniform vec3 foam_color : source_color = vec3(0.94, 0.98, 0.98);
uniform vec3 sky_color : source_color = vec3(0.60, 0.76, 0.86);
uniform float storm = 0.0;

varying float whirl_mask;
varying vec2 world_xz;
varying float crest;
varying vec2 wave_slope;

// A chop layer: the patch turned by (c, s) and scrolled downwind. Returns slope + height.
vec3 chop(vec2 p, vec2 cs, float size, float speed) {
	mat2 r = mat2(vec2(cs.x, -cs.y), vec2(cs.y, cs.x));
	vec3 t = texture(wave_tex, r * p / size - vec2(sea_time * speed / size, 0.0)).rgb;
	return vec3((t.rg * 2.0 - 1.0) * r, t.b - 0.5);
}

void vertex() {
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec2 slope;
	vec4 vortex = whirl_at(w);
	whirl_mask = vortex.w;
	vec3 d = sea_wave(w, shoal(w) * (1.0 - vortex.w), slope);
	d.y -= sink_depth(vortex, w);
	world_xz = w + d.xz;
	wave_slope = slope;
	crest = d.y;
	VERTEX += d;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

// Streamers wind clockwise. Integral angular repeats keep the texture seamless.
// Sample on world XZ after displacement so the pattern cannot travel with a crest.
vec3 whirl_foam(vec2 q, float texels) {
	float r = length(q);
	// The polar texture compresses towards the throat and at distant zooms.
	float lod = max(0.0, log2(max(texels, 0.01) * (0.92 + 0.43 / (r + 0.09))));
	float a = atan(q.y, q.x + 0.00001);
	float turn = a + 1.9 * log(r + 0.075) - sea_time * 0.58;
	vec2 uv = vec2(turn / TAU, r + sea_time * 0.16);
	vec3 eddy = textureLod(sea_tex, uv * vec2(2.0, 0.81), lod).rgb;
	float broken = textureLod(sea_tex, uv * vec2(6.0, 2.2) + eddy.bg * 0.045, lod + 0.65).r;
	float strand = 0.5 + 0.5 * sin(3.0 * turn + 4.0 * eddy.b + 1.3 * sin(a + r * 6.0));
	float spray = smoothstep(0.52, 0.88, 0.43 * strand + 0.31 * eddy.r + 0.42 * broken);
	float eye = smoothstep(0.075, 0.23, r + (eddy.b - 0.5) * 0.08);
	float lip = 1.0 - smoothstep(0.0, 0.13, abs(r - 0.23 + (eddy.b - 0.5) * 0.16));
	float rim = 1.0 - smoothstep(0.0, 0.15, abs(r - 0.91 + (eddy.b - 0.5) * 0.16));
	float froth = textureLod(sea_tex, uv * vec2(14.0, 7.0) + eddy.gb * 0.12, lod + 1.8).r;
	float white = max(spray, max(lip * 0.86, rim * 0.65) * (0.22 + broken)) * eye * (0.65 + 0.6 * froth);
	return vec3(white, strand * eye, eddy.b);
}

// Short-lived raindrop rings, anchored in metres. Each cell has its own clock,
// and the impact moves to a new point only after the old ring has faded.
vec3 rain_hits(vec2 p, vec2 chop_slope) {
	vec2 grid = p / 1.85;
	vec2 cell = floor(grid);
	float phase = fract(dot(cell, vec2(0.06711, 0.00584)) * 52.982);
	float t = sea_time * (1.02 + 0.73 * phase) + fract(phase * 79.9);
	vec3 h = fract(vec3(cell, floor(t)) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec2 offset = fract((h.xx + h.yz) * h.zy) - 0.5;
	vec2 d = fract(grid) - 0.5 - offset * 0.68 + chop_slope * 0.066;
	float r = length(d);
	float age = fract(t);
	float ring = 1.0 - smoothstep(0.0, 0.028, abs(r - 0.132 * sqrt(age)));
	float tap = (1.0 - smoothstep(0.0, 0.053, r)) * (1.0 - smoothstep(0.0, 0.12, age));
	float fade = 1.0 - smoothstep(0.0, 0.57, age);
	return vec3(d / max(r, 0.001) * ring * 0.17, tap * 0.42 + ring * 0.045) * fade;
}

void fragment() {
	vec2 p = world_xz;
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(60.0, 170.0, dist);
	float far = smoothstep(140.0, 520.0, dist);

	// Three turned copies at unrelated sizes: no visible tiling, detail at every zoom.
	vec3 a = chop(p, vec2(0.80, 0.60), 71.0, 3.1);
	vec3 b = chop(p, vec2(0.97, -0.26), 27.0, 2.0);
	vec3 c = chop(p, vec2(0.42, 0.91), 9.5, 1.2) * near;
	float rough = 0.78 + storm * 0.88;
	vec2 fine = (a.xy * 0.34 + b.xy * 0.25 + c.xy * 0.20) * rough * mix(1.0, 0.45, far);
	vec2 slope = wave_slope * 1.35 + fine;
	vec4 vortex = vec4(0.0);
	vec3 streaks = vec3(0.0);
	if (whirl_mask > 0.0) {
		vortex = whirl_at(p);
		float pixel = 2.0 * dist / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		streaks = whirl_foam(vortex.xy, pixel * float(textureSize(sea_tex, 0).x) / max(vortex.z, 1.0));
		float k = 1.0 + 14.0 * dot(vortex.xy, vortex.xy);
		vec2 radial = vortex.xy / max(length(vortex.xy), 0.01);
		vec2 spin = vec2(-radial.y, radial.x);
		// Analytic slope of the bowl plus small, mostly radial ripples.
		vec2 bank = 3.78 * vortex.xy / (k * k) * smoothstep(0.0, 6.0, -seabed_at(p));
		bank += radial * (0.16 * (streaks.z - 0.5) + fine.x * 0.65) + spin * fine.y * 0.24;
		slope = mix(slope, bank, vortex.w);
	}
	vec3 drops = vec3(0.0);
	if (storm > 0.25 && dist < 110.0) {
		drops = rain_hits(p, fine) * smoothstep(0.25, 1.0, storm) * (1.0 - smoothstep(42.0, 110.0, dist)) * (1.0 - vortex.w);
		slope += drops.xy;
	}
	vec3 n = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	vec4 s1 = texture(sea_tex, p / 23.0 + vec2(sea_time * 0.010, sea_time * 0.006) + fine * 0.05);
	vec4 s2 = texture(sea_tex, p.yx / 9.0 - vec2(sea_time * 0.012, 0.0) + fine * 0.08);
	float patches = texture(sea_tex, p / 410.0 + vec2(sea_time * 0.0011, 0.0)).b;

	// Colour from depth, bent by the ripples.
	float bed = seabed_at(p + fine * 6.5);
	float depth = max(0.0, -bed);
	float t = clamp(depth / 11.0, 0.0, 1.0);
	vec3 col = mix(shallow_color, mid_color, smoothstep(0.06, 0.55, t));
	col = mix(col, deep_color, smoothstep(0.42, 1.0, t));
	// Reefs: dark coral heads on the shelf, seen through the water.
	float reef = smoothstep(0.45, 0.71, texture(sea_tex, (p + fine * 4.0) / 97.0).b) * smoothstep(0.35, 0.62, texture(sea_tex, p / 37.0).r * 0.6 + s1.g * 0.25 + 0.12);
	reef *= smoothstep(1.0, 2.4, depth) * (1.0 - smoothstep(5.5, 9.0, depth));
	col = mix(col, vec3(0.012, 0.085, 0.095), reef * 0.75);
	// Sunlit sand with caustics in the last couple of metres.
	float clear = 1.0 - smoothstep(0.0, 2.4, depth);
	col = mix(col, sand_color * 0.86, clear * 0.55);
	float net = texture(sea_tex, p / 26.0 + vec2(sea_time * 0.018, 0.0)).a * texture(sea_tex, p.yx / 21.0 + vec2(0.0, sea_time * 0.021)).a;
	col += vec3(0.95, 1.0, 0.85) * net * 0.94 * (1.0 - smoothstep(0.8, 6.5, depth)) * (1.0 - night) * near;

	// Slow variation, and light glowing through the upper part of each swell.
	col *= mix(0.70, 1.19, patches);
	// Broad underwater streaks follow the swell beneath the fine ripples.
	float satin = smoothstep(0.36, 0.8, s1.b * 0.4 + patches * 0.6 + crest * 0.13);
	col += vec3(0.0, 0.038, 0.037) * satin * t * (1.0 - storm);
	float lift = crest / max(sea_state, 0.2) + (a.z + b.z * 0.6) * 0.55;
	col = mix(col, crest_color, smoothstep(0.15, 1.75, lift) * 0.42 * t);
	col *= mix(1.0, 0.90, (1.0 - smoothstep(-1.3, 0.0, lift)) * t);

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	col = mix(col, sky_color, clamp(fres * 0.75, 0.0, 0.75));

	// Whitecaps break on the steep tops only, thickest first, and trail into lace.
	float lace = s1.r * 0.62 + s2.r * 0.38;
	float breaking = lift * 0.50 + dot(fine, vec2(0.8, 0.6)) * 0.9 + (patches - 0.5) * 0.55 + storm * 0.42 - 0.62;
	float cap = smoothstep(0.0, 0.55, breaking);
	float foam = smoothstep(1.0 - cap * 0.75, 1.12 - cap * 0.55, lace) * smoothstep(0.0, 0.12, cap);
	foam = max(foam, smoothstep(0.80, 0.97, lace) * smoothstep(-0.30, 0.15, breaking) * 0.35);

	// Shore: a wash that climbs and drains, then rolling lines that thin out to sea.
	float wash = -seabed_at(p) + crest * 0.30 + sin(sea_time * 0.55 + patches * 9.0 + s1.b * 2.0) * 0.16;
	float ring = fract(wash * 0.44 + sea_time * 0.14 + s1.b * 0.46 + s2.b * 0.16);
	float line = smoothstep(0.42, 0.89, ring) * (1.0 - smoothstep(0.89, 1.0, ring));
	float shore = 1.0 - smoothstep(0.6, 6.0, wash);
	foam = max(foam, smoothstep(0.62, 0.95, lace * 0.62 + line * 0.55) * shore);
	foam = max(foam, (1.0 - smoothstep(0.08, 0.61, wash + (lace - 0.5) * 0.85)) * (0.39 + lace * 0.78));

	if (vortex.w > 0.0) {
		float r = length(vortex.xy);
		vec3 churn = col * 0.64 + crest_color * (0.21 + streaks.y * 0.62);
		churn *= mix(0.055, 1.0, smoothstep(0.05, 0.55, r));
		col = mix(col, churn, vortex.w);
		foam = mix(foam, clamp(streaks.x, 0.0, 1.0), vortex.w);
	}

	foam = max(foam, drops.z);
	float light = cloud_light(p);
	ALBEDO = mix(col, foam_color, foam * 0.94) * light;
	ROUGHNESS = mix(mix(0.235, 0.36, far), 0.9, foam);
	float eye = vortex.w * (1.0 - smoothstep(0.0, 0.26, length(vortex.xy)));
	SPECULAR = mix(0.43, 0.1, foam) * light * (1.0 - eye);
	EMISSION = col * mix(0.10, 0.055, night) * (1.0 - foam);
}
