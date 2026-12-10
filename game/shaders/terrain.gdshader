shader_type spatial;
render_mode cull_back;

uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_size;
uniform float night = 0.0;
uniform float rain = 0.0;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 f = texture(fog_tex, world_pos.xz / map_size).rg;
	float vis = max(f.r, f.g * 0.42);
	vis = max(vis, 0.08);
	vec3 col = pow(COLOR.rgb, vec3(2.2));  // vertex colors are sRGB; lighting works in linear
	col = mix(col, col * vec3(0.55, 0.6, 0.85), night * 0.6);
	col = mix(col, col * 0.85, rain);
	ALBEDO = col * vis;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
