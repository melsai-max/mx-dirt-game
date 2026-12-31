shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Vertex data: COLOR.r = track mask, COLOR.g = baked curvature AO, COLOR.ba = track direction (xz),
// UV2 = (metres across the track, metres along it). World xz is used for everything else.
uniform sampler2D dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float detail = 1.0;

varying vec3 wp;
varying vec3 wn;
varying float vdist;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

vec2 nrm(sampler2D t, vec2 uv) {
	return texture(t, uv).xy * 2.0 - 1.0;
}

void fragment() {
	float track = COLOR.r;
	float ao = COLOR.g;
	vec2 dir = COLOR.ba * 2.0 - 1.0;
	float dl = length(dir);
	dir = dl > 0.1 ? dir / dl : vec2(0.0, 1.0);
	vec3 along = vec3(dir.x, 0.0, dir.y);
	vec3 across = vec3(-dir.y, 0.0, dir.x);
	float ax = UV2.x;
	vec2 tuv = UV2;
	float fade_fine = (1.0 - smoothstep(16.0, 50.0, vdist)) * detail;
	float fade_mid = 1.0 - smoothstep(70.0, 180.0, vdist);
	float macro = texture(noise, wp.xz * 0.004).r;
	float mid = texture(noise, wp.xz * 0.035).g;
	float slope = 1.0 - wn.y;

	// grass: a 4 m tile for variation, a 1.1 m tile for blades
	vec3 g1 = texture(grass_a, wp.xz * 0.23).rgb;
	vec3 g2 = texture(grass_a, wp.xz * 0.9 + 0.37).rgb;
	// detail layers are normalised to their mean so they only modulate
	vec3 grass = g1 * 1.45 * mix(1.0, dot(g2, vec3(0.33)) / 0.21, fade_fine * 0.8);
	grass = mix(grass, grass * vec3(1.3, 1.1, 0.6), smoothstep(0.5, 0.82, macro));
	grass *= 0.85 + 0.3 * mid;

	// dirt: the coarse tile follows the track (tyre prints run along it), the fine one is world space
	vec3 d1 = texture(dirt_a, tuv * 0.6).rgb;
	vec3 d2 = texture(dirt_a, wp.xz * 2.2).rgb;
	vec3 dirt = d1 * 1.15 * mix(1.0, dot(d2, vec3(0.33)) / 0.27, fade_fine * 0.8);
	float centre = exp(-ax * ax / 9.0) * smoothstep(0.3, 1.0, track);
	dirt *= mix(1.1, 0.66, centre);              // the racing line is packed and damp
	dirt *= 0.9 + 0.2 * mid;

	float t = smoothstep(0.35, 0.65, track + (mid - 0.5) * 0.3 + slope * 0.6);
	ALBEDO = mix(grass, dirt, t) * (0.72 + 0.56 * ao);
	ROUGHNESS = mix(0.97, mix(0.9, 0.66, centre), t);
	SPECULAR = 0.18;

	vec2 gn = nrm(grass_n, wp.xz * 0.9) * 0.5 * fade_fine;
	vec2 dn1 = nrm(dirt_n, tuv * 0.6) * fade_mid;
	vec2 dn2 = nrm(dirt_n, wp.xz * 2.2) * 0.6 * fade_fine;
	// ruts: shallow grooves that run along the track
	float k = 6.2832 / 1.15;
	float rut_amp = 0.06 * smoothstep(0.25, 0.9, track) * (1.0 - 0.6 * slope) * fade_mid;
	float rut = cos(ax * k + mid * 2.5) * k * rut_amp;
	vec3 pg = vec3(gn.x, 0.0, gn.y);
	vec3 pd = dn1.x * across + dn1.y * along + vec3(dn2.x, 0.0, dn2.y) - across * rut;
	vec3 n = normalize(wn + mix(pg, pd, t));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
