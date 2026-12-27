shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D painting_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool is_back_face = false;
uniform float highlight_facedown_global = 0.0; // Pulsed 0..1 when player activates "Highlight Face-Down"

// Per-instance visual feedback only (face-up vs face-down uses separate shared materials so 1000+ pieces never overflow!)
// x = hover_amount, y = flash_amount, z = plated_tint, w = keystone_glow
instance uniform vec4 piece_state = vec4(0.0, 0.0, 0.0, 0.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	float hover_amount = piece_state.x;
	float flash_amount = piece_state.y;
	float plated_tint  = piece_state.z;
	float keystone_glow = piece_state.w;

	vec3 col;
	vec3 emit = vec3(0.0);

	if (is_back_face) {
		// Unmistakable puzzle-back texture: warm kraft/linen cardboard with crisp diagonal lattice + center motif
		vec2 lp = UV2;
		float paper_grain = (hash21(floor(lp * 36.0)) - 0.5) * 0.045;
		vec3 base_kraft = vec3(0.50, 0.44, 0.34) + vec3(paper_grain);

		vec2 diag = vec2(lp.x + lp.y, lp.x - lp.y) * 5.2;
		vec2 f = abs(fract(diag) - 0.5);
		float grid_line = smoothstep(0.42, 0.48, max(f.x, f.y));
		vec3 lattice_col = vec3(0.32, 0.27, 0.21);
		col = mix(base_kraft, lattice_col, grid_line * 0.65);

		float r = length(lp);
		float ring = smoothstep(0.025, 0.0, abs(r - 0.16));
		float dot_c = smoothstep(0.06, 0.03, r);
		col = mix(col, vec3(0.28, 0.23, 0.18), (ring * 0.55 + dot_c * 0.45));

		// Aggressive vivid RED highlight when player triggers "Highlight Face-Down"
		if (highlight_facedown_global > 0.01) {
			vec3 hi_col = vec3(1.0, 0.07, 0.12);
			col = mix(col, hi_col, highlight_facedown_global * 0.80);
			emit += hi_col * highlight_facedown_global * 0.90;
		}
	} else {
		col = texture(painting_tex, clamp(UV, vec2(0.001), vec2(0.999))).rgb;
	}

	// Hover / drag tint
	vec3 hover_col = is_back_face ? vec3(1.0, 0.35, 0.30) : vec3(0.45, 0.92, 0.86);
	col = mix(col, hover_col, hover_amount * 0.16);
	emit += hover_col * hover_amount * 0.12;

	// Subtle warm tint when resting on a Sorting Plate
	col = mix(col, vec3(0.96, 0.82, 0.44), plated_tint * 0.08);

	// Golden snap sheen when locking into a cluster
	col = mix(col, vec3(1.0, 0.94, 0.64), flash_amount * 0.68);
	emit += vec3(1.0, 0.88, 0.45) * flash_amount * 0.42;

	// Unmistakable pulsing gold aura + sweeping shine for interactive Hybrid pieces / sections
	if (keystone_glow > 0.01) {
		float pulse = 0.55 + 0.45 * sin(TIME * 5.0);
		vec2 lp = UV2;
		float edge_dist = max(abs(lp.x), abs(lp.y));
		float rim = smoothstep(0.28, 0.50, edge_dist);
		float sweep = smoothstep(0.72, 0.98, sin((lp.x + lp.y) * 5.5 - TIME * 4.2));
		vec3 gold_col = vec3(1.0, 0.84, 0.16);
		vec3 bright_gold = vec3(1.0, 0.96, 0.55);
		float wash = keystone_glow * (0.36 + 0.24 * pulse + 0.30 * rim);
		col = mix(col, gold_col, clamp(wash, 0.0, 0.82));
		col = mix(col, bright_gold, sweep * keystone_glow * 0.55);
		emit += gold_col * keystone_glow * (0.65 + 0.55 * pulse + 0.65 * rim);
		emit += bright_gold * sweep * keystone_glow * 0.85;
	}

	ALBEDO = col;
	ROUGHNESS = is_back_face ? 0.88 : 0.52;
	METALLIC = 0.03;
	EMISSION = emit;
}
