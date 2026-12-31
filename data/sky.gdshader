shader_type sky;
// Gradient sky, sun disc and glow from the scene's DirectionalLight, and two layers of
// noise clouds with a cheap self-shadow. Static, so the radiance map is baked once.
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform vec3 zenith : source_color = vec3(0.09, 0.27, 0.70);
uniform vec3 horizon : source_color = vec3(0.72, 0.80, 0.90);
uniform vec3 ground : source_color = vec3(0.30, 0.28, 0.24);
uniform float cover = 0.42;

void sky() {
	vec3 d = EYEDIR;
	vec3 s = LIGHT0_DIRECTION;
	float y = max(d.y, 0.0);
	vec3 col = mix(horizon, zenith, pow(y, 0.6));
	float sd = max(dot(d, s), 0.0);
	col += vec3(1.0, 0.85, 0.6) * (pow(sd, 14.0) * 0.05 + pow(sd, 160.0) * 0.5);
	col = mix(col, horizon * 1.05, pow(1.0 - y, 12.0) * 0.4);
	if (LIGHT0_ENABLED) {
		col += vec3(1.0, 0.96, 0.88) * smoothstep(0.99955, 0.99975, sd) * 14.0;
	}
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.15) * 0.05;
		float c1 = texture(noise, uv * 0.5 + vec2(0.13, 0.41)).r;
		float c2 = texture(noise, uv * 1.7 + vec2(0.7, 0.2)).g;
		float dens = c1 * 0.72 + c2 * 0.42;
		float cl = smoothstep(1.0 - cover, 1.0 - cover + 0.32, dens);
		vec2 uvs = (d + s * 0.07).xz / (d.y + 0.15) * 0.05;
		float c1s = texture(noise, uvs * 0.5 + vec2(0.13, 0.41)).r;
		float shade = clamp(1.0 - (c1s - c1) * 5.0, 0.5, 1.0);
		vec3 ccol = mix(vec3(0.50, 0.54, 0.64), vec3(1.15, 1.1, 1.05), shade);
		ccol += vec3(1.0, 0.9, 0.7) * pow(sd, 5.0) * 0.35;
		col = mix(col, ccol, cl * smoothstep(0.0, 0.18, d.y));
	} else {
		col = mix(horizon, ground, smoothstep(0.0, -0.08, d.y));
	}
	COLOR = col;
}
