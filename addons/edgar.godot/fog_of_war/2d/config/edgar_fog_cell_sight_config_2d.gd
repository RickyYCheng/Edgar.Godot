# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarFogCellSightConfig2D
extends EdgarFogRevealConfig2D
## Reveal grid cells around the observer, stopping at the first wall on each ray.

const _CellSight := preload("../internal/cell_sight.gd")

## Sight distance in grid cells.
@export_range(0, 256, 1, "or_greater") var vision_radius := 5:
	set(value):
		value = maxi(0, value)
		if vision_radius != value:
			vision_radius = value
			emit_changed()
## Poll only cells consulted by the last pass. Set to zero for static walls.
@export_range(0, 5, 0.05, "suffix:s") var blocker_refresh_interval := 0.15:
	set(value):
		if blocker_refresh_interval != value:
			blocker_refresh_interval = value
			emit_changed()


func create_reveal() -> EdgarFogReveal2D:
	return _CellSight.new(vision_radius, blocker_refresh_interval)


func uses_blockers() -> bool:
	return true
