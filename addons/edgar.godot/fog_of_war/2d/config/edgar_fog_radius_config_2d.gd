# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarFogRadiusConfig2D
extends EdgarFogRevealConfig2D
## Paint a continuous disk in local pixels, independent of tile boundaries.

const _RadiusReveal := preload("../internal/radius_reveal.gd")

@export_range(0, 4096, 0.25, "or_greater", "suffix:px") var brush_radius := 120.0:
	set(value):
		value = maxf(value, 0.0) if is_finite(value) else 0.0
		if brush_radius != value:
			brush_radius = value
			emit_changed()
## Bridge motion up to this distance. Longer jumps start a new stroke.
@export_range(0, 4096, 1, "or_greater", "suffix:px") var sweep_limit := 256.0:
	set(value):
		if sweep_limit != value:
			sweep_limit = value
			emit_changed()


func create_reveal() -> EdgarFogReveal2D:
	return _RadiusReveal.new(brush_radius, sweep_limit)
