shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 center_color : source_color = vec3(0.085, 0.165, 0.175);
uniform vec3 edge_color : source_color = vec3(0.025, 0.052, 0.062);
uniform vec3 trim_color : source_color = vec3(0.32, 0.27, 0.18);
uniform float grain_strength = 0.025;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	vec2 centered = (uv - 0.5) * 2.0;
	float radial = clamp(length(centered * vec2(0.85, 1.0)), 0.0, 1.35);

	// Subtle woven felt grain
	float fine_noise = hash21(floor(uv * 520.0)) - 0.5;
	float weave = (sin(uv.x * 900.0) * sin(uv.y * 900.0)) * 0.35;

	vec3 col = mix(center_color, edge_color, smoothstep(0.15, 1.25, radial));
	col += (fine_noise + weave * 0.4) * grain_strength;

	// Subtle inlaid Cultist-style outer border frame on the table
	vec2 edge_dist = min(uv, 1.0 - uv);
	float min_edge = min(edge_dist.x, edge_dist.y);
	// GLSL ES 3.0 / WebGL2 requires edge0 < edge1 in smoothstep().
	float outer_trim = (1.0 - smoothstep(0.020, 0.022, min_edge)) * smoothstep(0.015, 0.017, min_edge);
	float inner_trim = (1.0 - smoothstep(0.030, 0.032, min_edge)) * smoothstep(0.027, 0.029, min_edge);
	col = mix(col, trim_color, (outer_trim * 0.55 + inner_trim * 0.25));

	// Dark mahogany rim outside border
	if (min_edge < 0.015) {
		col = mix(vec3(0.04, 0.035, 0.032), vec3(0.09, 0.075, 0.06), min_edge / 0.015);
	}

	ALBEDO = col;
	ROUGHNESS = 0.88;
	METALLIC = 0.04;
}
