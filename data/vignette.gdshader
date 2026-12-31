shader_type canvas_item;
void fragment() {
	float r = length((UV - 0.5) * vec2(1.0, 0.8)) * 2.0;
	COLOR = vec4(0.02, 0.015, 0.01, smoothstep(0.6, 1.5, r) * 0.55);
}
