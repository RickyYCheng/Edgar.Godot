# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends CharacterBody2D
## A real body that walks across the seam, even outside the player's camera.

const Ink := preload("../shared/ink.gd")
const SHELL := preload("../art/bell_beetle.svg")
const TILE := 64

@export_range(40, 320, 1, "suffix:px/s") var speed := 156.0

var doorway := Vector2.ZERO
var _left := 0.0
var _right := 0.0
var _facing := 1
var _stride := 0.0


func place(joint: Vector2i, terrain: TileMapLayer, direction: int) -> void:
	doorway = Vector2(joint * TILE)
	_facing = direction
	# Follow the actual continuous ledge, stopping short of either lip.
	_left = doorway.x - _length(terrain, joint + Vector2i.LEFT, Vector2i.LEFT)
	_right = doorway.x + _length(terrain, joint, Vector2i.RIGHT)
	position = doorway + Vector2(-direction * TILE, -0.5)
	reset_physics_interpolation()


func _length(layer: TileMapLayer, start: Vector2i, step: Vector2i) -> float:
	var count := 0
	while count < 6 and layer.get_cell_source_id(start) >= 0 and layer.get_cell_source_id(start + Vector2i.UP) < 0:
		count += 1
		start += step
	return maxf(0, count * TILE - 42)


func walk(delta: float) -> void:
	if position.x >= _right:
		_facing = -1
	elif position.x <= _left:
		_facing = 1
	velocity.x = move_toward(velocity.x, _facing * speed, 1650.0 * delta)
	velocity.y = minf(velocity.y + 1920.0 * delta, 1280.0)
	var previous := position.x
	move_and_slide()
	_stride += absf(position.x - previous) * TAU / 88.0
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2(0, -3), 0, Vector2(1, 0.14))
	Ink.dot(self, Vector2.ZERO, 54, Color(Ink.NIGHT, 0.58))
	draw_set_transform(Vector2.ZERO)
	var bob := 2.7 * cos(2 * _stride)
	for leg in 3:
		var t := _stride + leg * PI
		var x := (leg - 1) * _facing
		var hip := Vector2(x * 18, -24 + bob)
		var knee := Vector2(x * 34 + 8 * sin(t), -29 + 4 * cos(t))
		var foot := Vector2(x * 40 + cos(t) * 12, -5 - 12 * maxf(0, sin(t)))
		draw_polyline(PackedVector2Array([hip, knee, foot]), Ink.INK, 11, true)
		draw_line(knee, foot, Color("ad583d"), 4, true)
		Ink.dot(self, foot, 6, Ink.INK)
	Ink.stamp(self, SHELL, Vector2(0, -46 + bob), 79, 0.065 * sin(_stride), Color.WHITE, _facing < 0)
