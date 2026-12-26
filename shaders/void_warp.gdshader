shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Niebla procedural suave bajo las mesas: evoluciona con la cantidad de Ascensos
// desde bruma abisal (warp_stage ~0.25) -> nebulosa cósmica (~0.60) -> remolinos lentos del Warp (~1.0).
// Diseñada con bajo contraste y movimiento lento para nunca cansar la vista.
uniform float warp_stage : hint_range(0.0, 1.0) = 0.0;
uniform float opacity_scale : hint_range(0.0, 1.0) = 0.85;
uniform float speed_scale : hint_range(0.0, 2.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.48;
	}
	return v;
}

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float radial = length(centered);
	// En GLSL ES 3.0 / WebGL2 `smoothstep(edge0, edge1, x)` requiere edge0 < edge1 (si no es undefined behavior).
	float edge_fade = 1.0 - smoothstep(0.25, 1.05, radial);

	float t = TIME * 0.045 * speed_scale;
	vec2 p = centered * 4.5;

	// Remolino suave y lento cuando el Warp está activo (warp_stage > 0.5)
	float swirl_amt = smoothstep(0.45, 1.0, warp_stage) * 1.15;
	float ang = swirl_amt * (0.65 / (0.45 + radial)) + t * 0.35 * swirl_amt;
	float ca = cos(ang);
	float sa = sin(ang);
	vec2 wp = mat2(vec2(ca, -sa), vec2(sa, ca)) * p;

	float n1 = fbm3(wp + vec2(t * 0.9, -t * 0.6));
	float n2 = fbm3(wp * 1.65 - vec2(t * 0.5, t * 0.8) + vec2(n1 * 1.15));

	vec3 mist_col = vec3(0.045, 0.135, 0.165);
	vec3 nebula_col = vec3(0.145, 0.085, 0.235);
	vec3 warp_col = vec3(0.220, 0.115, 0.305);
	vec3 wisp_col = vec3(0.150, 0.265, 0.285);

	vec3 base_col = mix(mist_col, nebula_col, smoothstep(0.15, 0.65, warp_stage));
	base_col = mix(base_col, warp_col, smoothstep(0.65, 1.0, warp_stage));
	vec3 final_col = mix(base_col, wisp_col, smoothstep(0.55, 0.88, n2) * 0.45);

	float cloud = smoothstep(0.28, 0.82, n1 * 0.6 + n2 * 0.4);
	float alpha = cloud * edge_fade * clamp(0.22 + warp_stage * 0.38, 0.0, 0.62) * opacity_scale;

	ALBEDO = final_col;
	ALPHA = alpha;
}
