shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;

uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_size;
uniform float night = 0.0;
uniform float rain = 0.0;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (NORMAL.y > 0.5) {
		VERTEX.y += 0.06 * sin(TIME * 1.6 + world_pos.x * 0.7 + world_pos.z * 0.4);
	}
}

void fragment() {
	vec2 f = texture(fog_tex, world_pos.xz / map_size).rg;
	float vis = max(max(f.r, f.g * 0.42), 0.08);
	vec3 col = pow(COLOR.rgb, vec3(2.2));  // vertex colors are sRGB; lighting works in linear
	col = mix(col, col * vec3(0.5, 0.55, 0.85), night * 0.6);
	float sparkle = 0.04 * sin(TIME * 3.0 + world_pos.x * 2.1) * sin(TIME * 2.3 + world_pos.z * 1.7);
	ALBEDO = (col + sparkle) * vis;
	ALPHA = mix(0.78, 0.86, rain);
	ROUGHNESS = 0.15;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
