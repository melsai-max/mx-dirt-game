shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_schlick_ggx;
// Alpha-cut cards for pine branches and grass clumps. Wind sways the top of the card.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform float sway = 0.0;
uniform float up_normal = 0.5;
uniform float cutoff = 0.45;
varying float top;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	top = 1.0 - UV.y;
	float g = sin(TIME * 1.4 + w.x * 0.35 + w.z * 0.27) + 0.4 * sin(TIME * 2.9 + w.z * 0.9 + w.x * 0.4);
	VERTEX.x += g * sway * top * top;
	VERTEX.z += g * 0.6 * sway * top * top;
}

void fragment() {
	vec4 c = texture(tex, UV);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	ALBEDO = c.rgb * COLOR.rgb * mix(0.55, 1.0, top);
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	NORMAL = normalize(mix(n, up, up_normal));
	BACKLIGHT = vec3(0.18, 0.22, 0.1);
}
