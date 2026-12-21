# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/actor.gd"
## Smooth discrete local or replicated steps into continuous travel.

const TILE := preload("vault.gd").TILE
const STEP := 0.15

var _cursor := Vector2.ZERO


func place(at: Vector2) -> void:
	position = at
	_cursor = at
	reset_pose()


func walk(target: Vector2, delta: float) -> void:
	var before := position
	# A small visual lag absorbs uneven frame pacing and rounds corners.
	var speed := maxf(TILE, _cursor.distance_to(target)) / STEP
	_cursor = _cursor.move_toward(target, speed * delta)
	position = position.lerp(_cursor, 1.0 - exp(-delta * 34.0))
	if position.distance_squared_to(target) < 0.01:
		position = target
	advance(position - before, delta)
