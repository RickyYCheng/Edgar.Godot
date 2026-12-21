// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

// RG stores hidden and explored coverage. Vertex tint is independent of
// the mask, so world and minimap can share textures and use different ink.
instance uniform float explored_opacity = 0.48;
instance uniform bool soft_edges = true;
varying vec4 fog_tint;
varying vec2 fog_position;

void vertex() {
	fog_tint = COLOR;
	fog_position = VERTEX;
}

// Combine the five binomial weights (1,4,6,4,1) and interpolation between
// cell centers into three bilinear taps per axis, including at patch seams.
vec3 fog_axis(float coord, float step_size, out vec3 weights) {
	float pixel = coord / step_size - 0.5;
	float t = fract(pixel);
	weights = vec3(5.0 - 4.0 * t, 10.0, 1.0 + 4.0 * t);
	vec3 offsets = vec3(4.0 - 3.0 * t, 4.0 + 2.0 * t, t) / weights;
	weights *= 0.0625;
	return (floor(pixel) + vec3(-1.5, 0.5, 2.5) + offsets) * step_size;
}

void fragment() {
	vec4 fog = fog_tint;
	// Untextured canvas rectangles already carry their uniform opacity.
	if (TEXTURE_PIXEL_SIZE.x < 1.0) {
		vec2 coverage = vec2(0.0);
		if (soft_edges) {
			vec3 wx, wy;
			vec3 x = fog_axis(UV.x, TEXTURE_PIXEL_SIZE.x, wx);
			vec3 y = fog_axis(UV.y, TEXTURE_PIXEL_SIZE.y, wy);
			for (int i = 0; i < 3; i++) {
				vec2 row = texture(TEXTURE, vec2(x.x, y[i])).rg * wx.x
					+ texture(TEXTURE, vec2(x.y, y[i])).rg * wx.y
					+ texture(TEXTURE, vec2(x.z, y[i])).rg * wx.z;
				coverage += row * wy[i];
			}
		} else {
			coverage = texture(TEXTURE, UV).rg;
		}
		fog.a *= coverage.r + explored_opacity * coverage.g;
	}
#ifdef EDGAR_FOG_INK
	COLOR = fog_ink(fog, fog_position);
#else
	COLOR = fog;
#endif
}
