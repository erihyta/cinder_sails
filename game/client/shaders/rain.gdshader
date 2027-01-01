shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform vec3 tint = vec3(1.0);
uniform float storm = 0.0;
varying float brightness;

void vertex() {
	// Local Y points down the trajectory. Project that direction onto the screen,
	// including foreshortening when looking straight down into the rain.
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	vec3 velocity = MODELVIEW_MATRIX[1].xyz;
	float depth = max(1.0, -p.z);
	vec2 down = velocity.xy + p.xy * (velocity.z / depth);
	float size = max(length(velocity), 0.001);
	float stretch = length(down) / size;
	vec2 dir = down / max(length(down), 0.0001);
	float pixel = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float seed = fract(float(INSTANCE_ID) * 0.618034);
	float close = 1.0 - smoothstep(14.0, 72.0, depth / size);
	float span = min(size * (0.87 + seed * 0.65) * stretch, pixel * VIEWPORT_SIZE.y * 0.052);
	float width = pixel * (1.55 + close * 1.55) * max(0.85, VIEWPORT_SIZE.y / 1080.0);
	p.xy += dir * max(span, width) * VERTEX.y + vec2(-dir.y, dir.x) * width * VERTEX.x;
	VERTEX = p;
	float life = smoothstep(0.0, 0.1, INSTANCE_CUSTOM.y) * (1.0 - smoothstep(0.80, 1.0, INSTANCE_CUSTOM.y));
	brightness = life * smoothstep(5.0, 24.0, depth / size) * (0.28 + seed * 0.32);
}

void fragment() {
	float along = smoothstep(0.0, 0.18, UV.y) * (1.0 - smoothstep(0.23, 1.0, UV.y));
	float across = 1.0 - smoothstep(0.0, 0.5, abs(UV.x - 0.5));
	ALBEDO = vec3(0.66, 0.83, 1.0) * tint;
	ALPHA = brightness * across * along * smoothstep(0.20, 0.72, storm);
}
