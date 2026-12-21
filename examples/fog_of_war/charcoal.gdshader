// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

shader_type canvas_item;
render_mode unshaded;

uniform float cell_size = 64.0;
uniform float grain : hint_range(0.0, 1.0) = 0.66;
varying vec2 paper;

void vertex() {
	// The same coordinates continue across every texture patch and solid fill.
	paper = VERTEX / cell_size;
}

float speck(vec2 p) {
	vec3 f = fract(p.xyx * vec3(0.1031, 0.1099, 0.1137));
	f += dot(f, f.yzx + 32.51);
	return fract((f.x + f.y) * f.z);
}

void fragment() {
	float raw = COLOR.a;
	float ink = speck(floor(paper * 19.0));
	float wash = speck(floor(paper * 5.0));
	float hatch = smoothstep(0.10, 0.30, fract(dot(paper, vec2(7.4, 5.1)) + ink * 0.15));
	float a = raw + grain * ((ink - 0.5) * 0.13 + (wash - 0.5) * 0.09);
	float memory = smoothstep(0.24, 0.39, a);
	float dark = smoothstep(0.69, 0.89, a);
	float scratches = (1.0 - hatch) * (1.0 - dark) * memory;
	float mask = mix(memory * 0.62, 1.0, dark) + grain * scratches * 0.34;
	vec3 charcoal = COLOR.rgb + (ink - 0.5) * vec3(0.028) * grain;
	COLOR = vec4(charcoal, mask);
}
