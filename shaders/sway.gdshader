shader_type spatial;
render_mode cull_disabled;

uniform vec4 albedo : source_color = vec4(0.3, 0.3, 0.32, 1.0);
uniform float amplitude = 0.06;
uniform float speed = 1.2;
uniform float hang_height = 1.0;   // length of the mesh in local units

void vertex() {
	float phase = MODEL_MATRIX[3].x * 0.7 + MODEL_MATRIX[3].z * 1.3;
	float w = clamp(-VERTEX.y / hang_height, 0.0, 1.0);
	w *= w;
	VERTEX.x += sin(TIME * speed + phase) * amplitude * w;
	VERTEX.z += cos(TIME * speed * 0.8 + phase * 1.7) * amplitude * 0.6 * w;
}

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = 0.9;
}