shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Eyes and teeth. They ignore the fog, so in the dark the smile arrives before the body does.

uniform vec3 tint : source_color = vec3(1.0, 0.98, 0.9);
uniform float power = 1.0;
uniform float grow = 0.0;          // metres added per metre of distance, so it still reads from far away
uniform float fade_from = 30.0;
uniform float fade_to = 48.0;
uniform vec3 fade_color : source_color = vec3(0.0);
varying float seen;

void vertex() {
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	seen = 1.0 - smoothstep(fade_from, fade_to, d);
	VERTEX += NORMAL * clamp(d - 5.0, 0.0, 45.0) * grow;
}

void fragment() {
	ALBEDO = mix(fade_color, tint * power, seen);
}
