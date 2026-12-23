shader_type spatial;
render_mode specular_disabled;
// Houses, button objects and the sleep room. One material for all of them, so each draws in one call.
// COLOR = paint (alpha 0: also multiplied by the house colour). UV2.x = tile number, UV2.y = 1 indoors.

uniform sampler2DArray tiles : source_color, filter_nearest_mipmap, repeat_enable;
uniform float indoor_ambient = 0.62;
instance uniform vec3 house_color : source_color = vec3(1.0);
instance uniform vec4 broken = vec4(0.0);   // x, z of a smashed window, 1 if it is in a side wall, 1 if it is smashed
const float STATIC_TILE = 6.0;
varying float indoor;

void vertex() {
	indoor = UV2.y;
	// The crossbars are the only corners this close to the middle of the wall. Folded into a point they are gone.
	if (broken.w > 0.5 && VERTEX.y > 0.4 && VERTEX.y < 2.0) {
		vec2 d = abs(VERTEX.xz - broken.xy);
		if ((broken.z > 0.5 ? d.x : d.y) < 0.05 && (broken.z > 0.5 ? d.y : d.x) < 0.72) VERTEX = vec3(broken.x, 1.2, broken.y);
	}
}

void fragment() {
	float tile = floor(UV2.x + 0.5);
	bool is_static = abs(tile - STATIC_TILE) < 0.5;
	// The TV noise changes 2.5 times a second: slow enough not to flash
	vec2 uv = is_static ? UV * 2.0 + vec2(0.37, 0.61) * floor(TIME * 2.5) : UV;
	ALBEDO = texture(tiles, vec3(uv, tile)).rgb * COLOR.rgb * mix(house_color, vec3(1.0), COLOR.a) * mix(vec3(1.0), vec3(1.16, 1.0, 0.8), indoor);
	EMISSION = is_static ? ALBEDO * 0.55 : vec3(0.0);
	AO = mix(1.0, indoor_ambient, indoor);
	ROUGHNESS = 1.0;
}

void light() {
	// The sun never reaches indoor surfaces, even past the shadow distance
	float open = LIGHT_IS_DIRECTIONAL ? 1.0 - indoor : 1.0;
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * open * LIGHT_COLOR / PI;
}
