// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

shader_type canvas_item;
render_mode unshaded;

uniform float cell_size = 64.0;
uniform float grain : hint_range(0.0, 1.0) = 0.66;

float speck(vec2 p) {
	vec3 f = fract(p.xyx * vec3(0.1031, 0.1099, 0.1137));
	f += dot(f, f.yzx + 32.51);
	return fract((f.x + f.y) * f.z);
}

vec4 fog_ink(vec4 fog, vec2 pixel) {
	vec2 paper = pixel / cell_size;
	float raw = fog.a;
	float ink = speck(floor(paper * 19.0));
	float wash = speck(floor(paper * 5.0));
	float hatch = smoothstep(0.10, 0.30, fract(dot(paper, vec2(7.4, 5.1)) + ink * 0.15));
	float a = raw + grain * ((ink - 0.5) * 0.13 + (wash - 0.5) * 0.09);
	float memory = smoothstep(0.24, 0.39, a);
	float dark = smoothstep(0.69, 0.89, a);
	float scratches = (1.0 - hatch) * (1.0 - dark) * memory;
	float mask = mix(memory * 0.62, 1.0, dark) + grain * scratches * 0.34;
	vec3 charcoal = fog.rgb + (ink - 0.5) * vec3(0.028) * grain;
	return vec4(charcoal, mask);
}

#define EDGAR_FOG_INK
#include "res://addons/edgar.godot/fog_of_war/2d/edgar_fog.gdshaderinc"
