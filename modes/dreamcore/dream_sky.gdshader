shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
// Painted on a big sphere. A real Sky would rebuild its reflections every frame while the colours change.

uniform sampler2D clouds : source_color, filter_nearest, repeat_enable;
uniform vec3 top : source_color = vec3(0.2, 0.5, 0.95);
uniform vec3 horizon : source_color = vec3(0.75, 0.88, 1.0);
uniform vec3 cloud_tint : source_color = vec3(1.0);
uniform float cloud_amount = 1.0;

void fragment() {
	float up = clamp(1.0 - UV.y * 2.0, 0.0, 1.0);   // 0 at the horizon, 1 overhead
	vec3 c = mix(horizon, top, smoothstep(0.0, 0.6, up));
	vec2 uv = vec2(UV.x, 1.0 - (up - 0.01) / 0.5);
	if (uv.y > 0.0 && uv.y < 1.0) {
		vec4 cl = textureLod(clouds, uv, 0.0);
		c = mix(c, cl.rgb * cloud_tint, cl.a * cloud_amount);
	}
	ALBEDO = c;
}
