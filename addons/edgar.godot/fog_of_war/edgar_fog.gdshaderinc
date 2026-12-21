// SPDX-FileCopyrightText: 2026 RickyYCheng
// SPDX-License-Identifier: MIT

// Each texel holds two eight-cell masks. Keep the per-view ink separate.
instance uniform float explored_opacity = 0.48;
instance uniform bool soft_edges = true;
varying vec4 fog_tint;
varying vec2 fog_position;

void vertex() {
	fog_tint = COLOR;
	fog_position = VERTEX;
}

// Apply [1, 4, 6, 4, 1] to the low five bits of both masks.
vec2 fog_weight(ivec2 bits) {
	ivec2 ends = (bits & ivec2(1)) + ((bits >> ivec2(4)) & ivec2(1));
	ivec2 sides = ((bits >> ivec2(1)) & ivec2(1)) + ((bits >> ivec2(3)) & ivec2(1));
	return vec2(ends + 4 * sides + 6 * ((bits >> ivec2(2)) & ivec2(1)));
}

void fragment() {
	vec4 fog = fog_tint;
	// Untextured canvas rectangles already carry their uniform opacity.
	if (TEXTURE_PIXEL_SIZE.x < 1.0) {
		vec2 cell = UV / TEXTURE_PIXEL_SIZE * vec2(8.0, 1.0);
		vec2 coverage = vec2(0.0);
		if (soft_edges) {
			// Two adjacent bytes cover both five-tap windows on each row.
			ivec2 start = ivec2(floor(cell - 0.5)) - ivec2(2);
			vec2 t = fract(cell - 0.5);
			float wy[6] = float[6](1.0 - t.y, 4.0 - 3.0 * t.y, 6.0 - 2.0 * t.y,
				4.0 + 2.0 * t.y, 1.0 + 3.0 * t.y, t.y);
			for (int i = 0; i < 6; i++) {
				ivec2 p = ivec2(start.x >> 3, start.y + i);
				ivec2 left = ivec2(texelFetch(TEXTURE, p, 0).rg * 255.0 + 0.5);
				ivec2 right = ivec2(texelFetch(TEXTURE, p + ivec2(1, 0), 0).rg * 255.0 + 0.5);
				ivec2 bits = (left | (right << ivec2(8))) >> ivec2(start.x & 7);
				coverage += mix(fog_weight(bits), fog_weight(bits >> ivec2(1)), t.x) * wy[i];
			}
			coverage *= 1.0 / 256.0;
		} else {
			ivec2 p = ivec2(int(cell.x) >> 3, int(cell.y));
			ivec2 bits = ivec2(texelFetch(TEXTURE, p, 0).rg * 255.0 + 0.5);
			coverage = vec2((bits >> ivec2(int(cell.x) & 7)) & ivec2(1));
		}
		fog.a *= 1.0 - mix(coverage.x, coverage.y, explored_opacity);
	}
#ifdef EDGAR_FOG_INK
	COLOR = fog_ink(fog, fog_position);
#else
	COLOR = fog;
#endif
}
