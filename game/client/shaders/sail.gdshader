shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Canvas: billows with the wind, flutters at the free edge, glows when backlit.
// UV = 0..1 over the sail (v = 0 at the yard), UV2.x = billow depth in metres,
// COLOR.a = 1 for square sails (billow along +x), 0 for fore-and-aft (billow along z),
// COLOR.r = 1 where the painted device goes.
#include "clouds.gdshaderinc"
global uniform float sea_time;
uniform sampler2D emblems : filter_linear_mipmap, repeat_disable;
instance uniform float set_amount = 1.0; // 0 furled .. 1 drawing full
instance uniform float billow = 1.0;     // signed for fore-and-aft sails
instance uniform float damage = 0.0;
instance uniform vec3 canvas : source_color = vec3(0.93, 0.87, 0.74);
instance uniform vec4 device : source_color = vec4(0.2, 0.4, 0.7, 0.0); // rgb paint, a = strength
instance uniform float device_index = 0.0;
instance uniform float bands = 0.0;
instance uniform vec3 border_color : source_color = vec3(0.2, 0.3, 0.4);
varying float mark;
varying vec2 wp;

void vertex() {
	float belly = sin(UV.x * PI) * sin(clamp(UV.y * 0.80 + 0.14, 0.0, 1.0) * PI);
	float flutter = sin(sea_time * 5.0 + UV.x * 6.0 + UV.y * 4.0 + VERTEX.y) * 0.035 * UV.y;
	float folds = sin(UV.x * 31.4159 + UV.y * 1.4) * 0.025 * UV.y;
	float push = UV2.x * (belly + flutter + folds) * set_amount;
	mark = COLOR.r;
	if (COLOR.a > 0.5) {
		VERTEX.x += push * abs(billow);
		NORMAL = normalize(vec3(1.0, cos(UV.y * PI) * -0.45, -cos(UV.x * PI) * 0.65));
	} else {
		VERTEX.z += push * billow;
		NORMAL = normalize(vec3(cos(UV.x * PI) * 0.5, 0.1, sign(billow + 0.001)));
	}
	// Furl towards the yard (UV2.y stores each vertex's drop below it).
	VERTEX.y += UV2.y * (1.0 - set_amount) * 0.88;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float weave = texture(sea_tex, UV * vec2(0.9, 0.6)).b;
	// Dyed outer panels, with a narrow gold piping inside the border.
	float hem = min(UV.x, 1.0 - UV.x);
	float border = 0.065 + bands * 0.023;
	float edge = 1.0 - smoothstep(border - 0.006, border + 0.006, hem);
	float piping = 1.0 - smoothstep(0.008, 0.02, abs(hem - border - 0.025));
	if (bands == 1.0 || bands == 2.0) {
		edge = max(edge, smoothstep(0.86, 0.873, UV.y));
		piping = max(piping, 1.0 - smoothstep(0.008, 0.02, abs(UV.y - 0.83)));
	} else if (bands == 3.0) {
		edge = max(edge, 0.46 * step(0.55, fract(UV.x * 7.0)));
	} else if (bands == 4.0) {
		edge = max(edge, step(0.80, UV.y) * step(0.5, fract(UV.x * 8.0)));
	}
	// Pick up the hull paint at the foot, reserve the emblem for the faction.
	vec3 dye = mix(device.rgb, border_color, smoothstep(0.81, 0.87, UV.y) * 0.85);
	vec3 c = mix(canvas, dye, edge * device.a);
	c = mix(c, vec3(0.94, 0.55, 0.13), piping * device.a);
	float pleat = cos(UV.x * 31.4159 + UV.y * 1.4);
	c *= mix(0.80, 1.08, weave) * (0.94 + 0.09 * pleat * UV.y);
	c *= mix(0.64, 1.0, smoothstep(0.0, 0.22, UV.y));
	// Sewn cloths, reef bands with their points, bolt rope round the edge.
	c *= 1.0 - 0.13 * (1.0 - smoothstep(0.0, 0.05, abs(fract(UV.x * 7.0) - 0.5) * 2.0));
	float reef = 1.0 - smoothstep(0.004, 0.012, abs(UV.y - 0.24));
	c *= 1.0 - 0.16 * reef;
	float points = step(abs(fract(UV.x * 14.0) - 0.5), 0.07) * step(0.24, UV.y) * step(UV.y, 0.33);
	c *= 1.0 - 0.22 * points;
	vec2 e = abs(UV - 0.5) * 2.0;
	c *= 1.0 - 0.22 * smoothstep(0.95, 1.0, max(e.x, e.y));
	if (mark > 0.5 && device.a > 0.0) {
		vec2 q = (UV - vec2(0.5, 0.455)) * vec2(1.64, 1.45) + 0.5;
		if (q.x > 0.0 && q.x < 1.0 && q.y > 0.0 && q.y < 1.0) {
			float d = textureGrad(emblems, vec2((q.x + device_index) / 3.0, q.y), dFdx(q) / vec2(3.0, 1.0), dFdy(q) / vec2(3.0, 1.0)).r;
			c = mix(c, device.rgb * mix(0.8, 1.05, weave), d * device.a * mix(0.75, 1.0, weave));
		}
	}
	float holes = texture(sea_tex, UV * 0.8 + 0.37).g;
	if (holes < damage * 0.5 && set_amount > 0.3) {
		discard;
	}
	float light = cloud_light(wp);
	ALBEDO = c * light;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	BACKLIGHT = c * 0.42 * light;
}
