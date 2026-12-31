shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Biomes by height, slope and noise: sand, dry grass, dirt (track, from COLOR.r), rock, snow.
// Vertex data: COLOR.r = track mask, COLOR.g = baked curvature AO, COLOR.ba = track direction (xz),
// UV2 = (metres across the track, metres along it); zero outside the track.
uniform sampler2D dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float detail = 1.0;
uniform float snow_line = 400.0;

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

float lum(vec3 c) {
	return dot(c, vec3(0.33));
}

void fragment() {
	float track = COLOR.r;
	float ao = COLOR.g;
	vec2 dir = COLOR.ba * 2.0 - 1.0;
	float dl = length(dir);
	bool on_track = dl > 0.1;
	dir = on_track ? dir / dl : vec2(0.0, 1.0);
	vec3 along = vec3(dir.x, 0.0, dir.y);
	vec3 across = vec3(-dir.y, 0.0, dir.x);
	float ax = UV2.x;
	vec2 tuv = on_track ? UV2 : wp.xz;
	float fade_fine = (1.0 - smoothstep(16.0, 50.0, vdist)) * detail;
	float fade_mid = 1.0 - smoothstep(70.0, 180.0, vdist);
	float macro = texture(noise, wp.xz * 0.004).r;
	float macro2 = texture(noise, wp.xz * 0.0011 + 0.3).g;
	float mid = texture(noise, wp.xz * 0.035).g;
	float slope = 1.0 - wn.y;
	float hgt = wp.y;
	float near_track = 1.0 - smoothstep(150.0, 260.0, length(wp.xz));

	// layer weights
	float t = smoothstep(0.35, 0.65, track + (mid - 0.5) * 0.3 + slope * 0.6 * step(0.01, track));
	float gw = smoothstep(0.56, 0.72, macro + near_track * 0.34) * (1.0 - smoothstep(0.18, 0.34, slope)) * (1.0 - smoothstep(110.0, 190.0, hgt)) * (0.55 + 0.45 * near_track);
	// mountain soil: dirt and scree take over from sand with height
	float mw = smoothstep(35.0, 80.0, hgt + (macro2 - 0.5) * 30.0);
	float rw = smoothstep(mix(0.30, 0.17, mw), mix(0.48, 0.34, mw), slope + (mid - 0.5) * 0.16);
	rw = max(rw, smoothstep(230.0, 340.0, hgt + (macro2 - 0.5) * 80.0) * 0.7);
	rw = max(rw, smoothstep(70.0, 220.0, hgt) * smoothstep(0.08, 0.2, slope) * 0.8);
	float sw = smoothstep(snow_line - 25.0, snow_line + 30.0, hgt + (macro - 0.5) * 70.0) * (1.0 - smoothstep(0.45, 0.72, slope));

	// sand: the base of the desert
	vec3 s1 = texture(sand_a, wp.xz * 0.34).rgb;
	vec3 sand = s1 * mix(1.0, lum(texture(sand_a, wp.xz * 1.7 + 0.2).rgb) / 0.62, fade_fine * 0.7);
	sand *= (0.84 + 0.2 * mid) * (0.86 + 0.25 * macro2);
	vec2 sn = nrm(sand_n, wp.xz * 0.34) * 0.6 * fade_mid + nrm(sand_n, wp.xz * 1.7 + 0.2) * 0.35 * fade_fine;
	vec3 alb = sand;
	float rough = 0.92;
	vec3 pert = vec3(sn.x, 0.0, sn.y);

	// dry grass, greener around the track
	if (gw > 0.002) {
		vec3 g1 = texture(grass_a, wp.xz * 0.23).rgb;
		vec3 grass = g1 * 1.45 * mix(1.0, lum(texture(grass_a, wp.xz * 0.9 + 0.37).rgb) / 0.21, fade_fine * 0.8);
		grass = mix(grass * vec3(1.25, 0.95, 0.5), grass, near_track * 0.8);
		grass = mix(grass, grass * vec3(1.3, 1.1, 0.6), smoothstep(0.5, 0.82, macro));
		grass *= 0.85 + 0.3 * mid;
		vec2 gn = nrm(grass_n, wp.xz * 0.9) * 0.5 * fade_fine;
		alb = mix(alb, grass, gw);
		rough = mix(rough, 0.97, gw);
		pert = mix(pert, vec3(gn.x, 0.0, gn.y), gw);
	}

	// dirt: tyre prints run along the track, the racing line is packed and damp; also mountain soil
	t = max(t, mw * (1.0 - gw) * 0.85);
	if (t > 0.002) {
		vec3 d1 = texture(dirt_a, tuv * 0.6).rgb;
		vec3 dirt = d1 * 1.15 * mix(1.0, lum(texture(dirt_a, wp.xz * 2.2).rgb) / 0.27, fade_fine * 0.8);
		float centre = exp(-ax * ax / 9.0) * smoothstep(0.3, 1.0, track) * float(on_track);
		dirt *= mix(1.1, 0.66, centre);
		dirt *= 0.9 + 0.2 * mid;
		vec2 dn1 = nrm(dirt_n, tuv * 0.6) * fade_mid;
		vec2 dn2 = nrm(dirt_n, wp.xz * 2.2) * 0.6 * fade_fine;
		float k = 6.2832 / 1.15;
		float rut_amp = 0.06 * smoothstep(0.25, 0.9, track) * (1.0 - 0.6 * slope) * fade_mid * float(on_track);
		float rut = cos(ax * k + mid * 2.5) * k * rut_amp;
		vec3 pd = dn1.x * across + dn1.y * along + vec3(dn2.x, 0.0, dn2.y) - across * rut;
		alb = mix(alb, dirt, t);
		rough = mix(rough, mix(0.9, 0.66, centre), t);
		pert = mix(pert, pd, t);
	}

	// rock on steep faces and high up: projected along the face, not from above
	float rwt = rw * (1.0 - t);
	if (rwt > 0.002) {
		vec3 bw = abs(wn);
		bw = bw * bw * bw * bw;
		bw /= bw.x + bw.y + bw.z;
		vec3 rock = texture(rock_a, wp.xz * 0.19).rgb * bw.y + texture(rock_a, wp.zy * 0.19).rgb * bw.x + texture(rock_a, wp.xy * 0.19).rgb * bw.z;
		rock *= mix(1.0, lum(texture(rock_a, wp.xz * 0.9 + wp.y * 0.3).rgb) / 0.34, fade_fine * 0.6);
		rock *= 0.9 + 0.2 * macro2;
		vec2 rn = nrm(rock_n, wp.xz * 0.19) * fade_mid;
		alb = mix(alb, rock, rwt);
		rough = mix(rough, 0.88, rwt);
		pert = mix(pert, vec3(rn.x, 0.0, rn.y) * bw.y, rwt);
	}

	// snow
	if (sw > 0.002) {
		vec3 snow = vec3(0.90, 0.93, 1.0) * (0.9 + 0.1 * mid);
		alb = mix(alb, snow, sw);
		rough = mix(rough, 0.55, sw);
		pert = mix(pert, vec3(0.0), sw * 0.8);
	}

	ALBEDO = alb * (0.72 + 0.56 * ao);
	ROUGHNESS = rough;
	SPECULAR = 0.18;
	vec3 n = normalize(wn + pert);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
