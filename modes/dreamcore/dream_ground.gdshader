shader_type spatial;
render_mode specular_disabled;

uniform sampler2D grass : source_color, filter_nearest_mipmap, repeat_enable;
uniform float sick : hint_range(0.0, 1.0) = 0.0;   // rises with every pressed button
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec3 c = texture(grass, ground * 0.25).rgb;
	// Broad mown-looking bands, so far hills don't turn into one flat colour
	c *= 0.93 + 0.07 * sin(ground.x * 0.11 + sin(ground.y * 0.07) * 2.0);
	float grey = dot(c, vec3(0.3, 0.6, 0.1));
	ALBEDO = mix(c, vec3(grey * 1.25, grey * 0.88, grey * 0.62), sick * 0.8);
	ROUGHNESS = 1.0;
}

void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
}
