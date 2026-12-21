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


## Integrate an exponential follower assuming the target travels between the
## two samples. A stationary-target lerp changes the lag on long frames.
static func follow(current: Vector2, from: Vector2, to: Vector2, elapsed: float) -> Vector2:
	if elapsed <= 0.0:
		return current
	var weight := 1.0 - exp(-elapsed)
	return current.lerp(from, weight) + (to - from) * (1.0 - weight / elapsed)


func walk(target: Vector2, delta: float) -> void:
	if delta <= 0.0:
		return
	var before := position
	# A tick can advance the target just before we reach the last cell.
	# Keep a steady pace there and only accelerate to catch up missed steps.
	var speed := maxf(TILE, _cursor.distance_to(target) - TILE * 0.5) / STEP
	var previous := _cursor
	_cursor = _cursor.move_toward(target, speed * delta)
	position = follow(position, previous, _cursor, delta * 44.0)
	if position.distance_squared_to(target) < 0.01:
		position = target
	advance(position - before, delta)
