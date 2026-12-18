shader_type canvas_item;

// ============================================================
//  FUTURISTIC HUD TEXT
//  Gradient + Neon Rim + Chromatic + Scan + Shine + Glitch
// ============================================================

group_uniforms Gradient;
uniform vec4 top_color : source_color = vec4(0.85, 0.98, 1.0, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.15, 0.55, 1.0, 1.0);
uniform float gradient_mix : hint_range(0.0, 1.0) = 1.0;
uniform float gradient_power : hint_range(0.3, 3.0) = 1.1;

group_uniforms Neon_Rim;
uniform vec4 rim_color : source_color = vec4(0.2, 0.95, 1.0, 0.95);
uniform float rim_width : hint_range(0.0, 5.0) = 1.6;
uniform float rim_intensity : hint_range(0.0, 2.5) = 1.2;
uniform float rim_pulse_speed : hint_range(0.0, 12.0) = 3.5;
uniform float rim_pulse_amount : hint_range(0.0, 0.6) = 0.25;

group_uniforms Outer_Glow;
uniform bool use_glow = true;
uniform vec4 glow_color : source_color = vec4(0.1, 0.75, 1.0, 0.8);
uniform float glow_size : hint_range(0.0, 10.0) = 3.5;
uniform float glow_intensity : hint_range(0.0, 2.5) = 1.1;

group_uniforms Chromatic;
uniform float chroma_split : hint_range(0.0, 5.0) = 1.4;
uniform float chroma_pulse : hint_range(0.0, 2.0) = 0.35;
uniform float chroma_boost : hint_range(0.0, 1.0) = 0.45;

group_uniforms Scanlines;
uniform float scanline_density : hint_range(0.0, 200.0) = 52.0;
uniform float scanline_strength : hint_range(0.0, 0.7) = 0.18;
uniform float scanline_scroll : hint_range(-20.0, 20.0) = 7.0;

group_uniforms Shine;
uniform vec4 shine_color : source_color = vec4(1.0, 1.0, 1.0, 0.75);
uniform float shine_width : hint_range(0.02, 0.45) = 0.1;
uniform float shine_speed : hint_range(0.0, 4.0) = 0.9;
uniform float shine_angle : hint_range(-1.5, 1.5) = 0.4;

group_uniforms Motion;
uniform float wave_amp : hint_range(0.0, 12.0) = 0.0;   // keep 0 for stable HUD numbers
uniform float wave_freq : hint_range(0.0, 20.0) = 6.0;
uniform float wave_speed : hint_range(0.0, 15.0) = 4.0;

group_uniforms Glitch;
uniform float glitch_amount : hint_range(0.0, 1.0) = 0.0;
uniform float glitch_speed : hint_range(1.0, 30.0) = 14.0;
uniform float glitch_rgb_split : hint_range(0.0, 5.0) = 2.0;

group_uniforms Global;
uniform float brightness : hint_range(0.5, 2.5) = 1.15;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float energy_mix : hint_range(0.0, 1.0) = 0.35;  // extra cyan energy on edges

varying vec2 local_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	local_pos = VERTEX;
	if (wave_amp > 0.001) {
		VERTEX.y += sin(TIME * wave_speed + UV.x * wave_freq) * wave_amp;
	}
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec2 uv = UV;

	// --- Occasional glitch slice ---
	if (glitch_amount > 0.001) {
		float t = TIME * glitch_speed;
		float line = floor(uv.y * 28.0);
		float trigger = step(0.96, hash11(line + floor(t)));
		float shift = (hash11(line * 3.1 + t) - 0.5) * glitch_amount * 0.04;
		uv.x += shift * trigger;
	}

	// --- Chromatic split (animated) ---
	float chroma_mod = 1.0 + sin(TIME * 4.0) * chroma_pulse;
	float split = chroma_split * chroma_mod;
	vec2 off = px * split;

	float a_r = texture(TEXTURE, uv + vec2(off.x, 0.0)).a;
	float a_g = texture(TEXTURE, uv).a;
	float a_b = texture(TEXTURE, uv - vec2(off.x, 0.0)).a;

	if (glitch_amount > 0.001) {
		float g_off = px.x * glitch_rgb_split * glitch_amount;
		a_r = max(a_r, texture(TEXTURE, uv + vec2(g_off, 0.0)).a);
		a_b = max(a_b, texture(TEXTURE, uv - vec2(g_off, 0.0)).a);
	}

	float core_a = a_g;
	float broad_a = max(a_g, max(a_r, a_b) * 0.8);

	// --- Vertical gradient ---
	float gy = pow(clamp(uv.y, 0.0, 1.0), gradient_power);
	vec3 grad = mix(top_color.rgb, bottom_color.rgb, gy);

	// Chromatic tint on the split channels
	vec3 rgb;
	rgb.r = a_r > 0.01 ? mix(grad.r, 1.0, chroma_boost * 0.5) : 0.0;
	rgb.g = a_g > 0.01 ? grad.g : 0.0;
	rgb.b = a_b > 0.01 ? mix(grad.b, 1.0, chroma_boost * 0.5) : 0.0;
	rgb = mix(grad * core_a, rgb, 0.7);
	rgb = mix(COLOR.rgb * core_a, rgb, gradient_mix);

	// --- Outer glow ---
	float glow = 0.0;
	if (use_glow && glow_size > 0.0) {
		for (int i = 1; i <= 4; i++) {
			float s = glow_size * (float(i) / 4.0);
			glow += texture(TEXTURE, uv + vec2( s,  0.0) * px).a;
			glow += texture(TEXTURE, uv + vec2(-s,  0.0) * px).a;
			glow += texture(TEXTURE, uv + vec2( 0.0,  s) * px).a;
			glow += texture(TEXTURE, uv + vec2( 0.0, -s) * px).a;
		}
		glow = (glow / 16.0);
		glow = max(0.0, glow - core_a * 0.65) * glow_intensity;
	}

	// --- Neon rim / edge ---
	float rim = 0.0;
	if (rim_width > 0.0) {
		vec2 r = px * rim_width;
		float n = 0.0;
		n = max(n, texture(TEXTURE, uv + vec2( r.x,  0.0)).a);
		n = max(n, texture(TEXTURE, uv + vec2(-r.x,  0.0)).a);
		n = max(n, texture(TEXTURE, uv + vec2( 0.0,  r.y)).a);
		n = max(n, texture(TEXTURE, uv + vec2( 0.0, -r.y)).a);
		n = max(n, texture(TEXTURE, uv + vec2( r.x,  r.y)).a);
		n = max(n, texture(TEXTURE, uv + vec2(-r.x,  r.y)).a);
		n = max(n, texture(TEXTURE, uv + vec2( r.x, -r.y)).a);
		n = max(n, texture(TEXTURE, uv + vec2(-r.x, -r.y)).a);
		rim = max(0.0, n - core_a);
		float pulse = 1.0 + sin(TIME * rim_pulse_speed) * rim_pulse_amount;
		rim *= rim_intensity * pulse;
	}

	// Apply rim + energy
	rgb = mix(rgb, rim_color.rgb, rim * rim_color.a);
	rgb = mix(rgb, glow_color.rgb, energy_mix * rim);

	// Add outer glow contribution
	rgb += glow_color.rgb * glow * glow_color.a;

	// --- Scanlines ---
	float scan = 0.5 + 0.5 * sin(local_pos.y * scanline_density * 0.08 - TIME * scanline_scroll);
	rgb *= 1.0 - scanline_strength * (1.0 - scan);

	// --- Diagonal shine sweep ---
	float shine_pos = fract(TIME * shine_speed);
	float axis = uv.x * cos(shine_angle) + uv.y * sin(shine_angle);
	float band = smoothstep(shine_width, 0.0, abs(axis - (shine_pos * 1.5 - 0.25)));
	rgb = mix(rgb, shine_color.rgb, band * shine_color.a * core_a);

	// --- Final ---
	rgb *= brightness;

	float alpha = clamp(broad_a + rim * 0.55 + glow * 0.45, 0.0, 1.0);
	alpha *= opacity * COLOR.a;

	COLOR = vec4(rgb, alpha);
}