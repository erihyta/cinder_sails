shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Aiming marks lying on the sea (or the land, where a mortar can reach it).
// shape 0: a capsule outline, UV = metres from its middle, size = (half length, radius).
// shape 1: a range circle, UV = (-1..1 round it, 0..1 across its band), size.x = range.
#include "waves.gdshaderinc"
instance uniform vec4 place = vec4(0.0); // centre, direction of local x
instance uniform vec2 size = vec2(5.0, 2.0);
instance uniform vec4 paint : source_color = vec4(1.0);
instance uniform float fill = 0.0;
uniform int shape = 0;
uniform float width = 0.3; // metres; follows the zoom
varying vec2 at;
const float BAND = 16.0; // metres the glow reaches in from the circle

void vertex() {
	vec2 side = vec2(-place.w, place.z);
	vec2 p;
	if (shape == 0) {
		at = VERTEX.xz * (vec2(size.x, 0.0) + size.y + width * 2.0);
		p = place.xy + place.zw * at.x + side * at.y;
	} else {
		float a = VERTEX.x * PI;
		float r = size.x + mix(-BAND, width * 5.0, VERTEX.z);
		at = vec2(a, size.x - r);
		p = place.xy + (place.zw * cos(a) + side * sin(a)) * r;
	}
	float y = max(sea_height(p), seabed_at(p) + 0.3) + 0.05;
	vec3 v = (VIEW_MATRIX * vec4(p.x, y, p.y, 1.0)).xyz;
	VERTEX = v * (1.0 - 0.6 / max(length(v), 1.0));
}

void fragment() {
	float line;
	float inside;
	if (shape == 0) {
		float d = length(vec2(max(abs(at.x) - size.x, 0.0), at.y)) - size.y;
		line = 1.0 - smoothstep(width * 0.4, width, abs(d));
		inside = 1.0 - smoothstep(-width, 0.0, d);
	} else {
		// A thin bright rim, a soft glow fading inwards, and a slow glint going round.
		float glint = 0.80 + 0.20 * sin(at.x * 3.0 - sea_time * 1.3);
		line = (1.0 - smoothstep(width * 0.3, width * 1.1, abs(at.y))) * glint;
		inside = at.y > 0.0 ? pow(1.0 - min(at.y / BAND, 1.0), 2.0) * glint : exp(at.y / width) * 1.2;
	}
	ALBEDO = paint.rgb;
	ALPHA = paint.a * max(line, inside * fill);
}
