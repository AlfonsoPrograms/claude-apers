shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, blend_mix;

// VR-safe proximity dread overlay parented to XRCamera3D (CanvasLayer is invisible in VR).
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.5) = 0.14;
uniform float max_alpha : hint_range(0.0, 1.0) = 0.86;
uniform float noise_time = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered) * 2.0; // 0 center, ~1.41 corners

	// Inner clear radius closes in as monster gets closer / pulses gently.
	float eff = clamp(intensity * (0.86 + 0.22 * pulse), 0.0, 1.0);
	float inner_r = mix(1.05, 0.28, eff);
	float outer_r = mix(1.42, 0.92, eff);
	float vig = smoothstep(inner_r, outer_r, dist);

	// Subtle dark crimson edge tint mixed into pure black tunnel vignette.
	float crimson_amt = vig * eff * (0.28 + 0.32 * pulse);
	vec3 col = mix(vec3(0.01, 0.005, 0.008), vec3(0.30, 0.02, 0.025), crimson_amt);

	// Cheap high-frequency static grain concentrated near the darkened edges.
	float n = hash12(floor(UV * 160.0) + vec2(noise_time * 13.7, noise_time * 7.3)) - 0.5;
	float grain = n * grain_strength * eff * (0.35 + 0.65 * vig);
	col = clamp(col + vec3(grain), vec3(0.0), vec3(1.0));

	float alpha = clamp((vig * 0.92 + abs(grain) * 0.45) * eff * max_alpha, 0.0, max_alpha);
	ALBEDO = col;
	ALPHA = alpha;
}
