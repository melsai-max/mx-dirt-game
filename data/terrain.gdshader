shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float big = texture(noise_tex, wp.xz * 0.012).r;
	float mid = texture(noise_tex, wp.xz * 0.09).r;
	float fine = texture(noise_tex, wp.xz * 0.55).r;
	vec3 dirt = mix(vec3(0.15, 0.075, 0.035), vec3(0.36, 0.205, 0.10), clamp(mid * 0.75 + fine * 0.5 - 0.12, 0.0, 1.0));
	dirt *= 0.82 + COLOR.g * 0.5;
	vec3 grass = mix(vec3(0.10, 0.19, 0.035), vec3(0.21, 0.27, 0.06), clamp(big * 0.7 + fine * 0.5 - 0.1, 0.0, 1.0));
	grass = mix(grass, vec3(0.42, 0.33, 0.16), smoothstep(0.58, 0.8, big) * 0.6);
	float m = smoothstep(0.35, 0.65, COLOR.r + (mid - 0.5) * 0.5);
	ALBEDO = mix(grass, dirt, m);
	ROUGHNESS = 1.0;
}
