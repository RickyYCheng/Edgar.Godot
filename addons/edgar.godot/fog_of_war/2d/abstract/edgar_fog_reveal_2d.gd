# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@abstract
class_name EdgarFogReveal2D
extends RefCounted
## Per-observer reveal rule. The view supplies inputs in fog-local coordinates.
## No scene tree is required when supplying the same inputs directly.

## Observer pose in the brush's coordinate system.
var transform := Transform2D.IDENTITY
## Corresponding grid cell, including the view's partial edge cells.
var cell: Vector2i
## Optional (cell: Vector2i) -> bool. A missing query means an open map.
var blocker_query: Callable
## When true, earlier sight becomes explored at the start of a visibility pass.
var dim_explored := true


## Return false to keep the previous pass. A new instance receives a first
## sample before the view starts checking this method.
func needs_update(_delta: float) -> bool:
	return true


## Add this observer's sight. The caller owns batch_update and begins the
## visibility pass once, even when several observers share a grid.
@abstract func paint(brush: EdgarFogBrush) -> void
