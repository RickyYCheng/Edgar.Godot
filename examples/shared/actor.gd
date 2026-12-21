# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Feet are at the origin. The same cutout works in either projection.

const Ink := preload("ink.gd")
const WICK := preload("../art/wick.svg")
const ROOK := preload("../art/rook.svg")

var guest := false
var height := 132.0
var face := 1
var stride := 0.0
var air := false
var squash := 0.0
var _frame := 0
var _clock := 0.0


func _process(delta: float) -> void:
	_clock += delta
	squash = move_toward(squash, 0.0, delta * 1.8)
	var next := floori(_clock * 16.0)
	if _frame != next or stride != 0 or squash != 0:
		_frame = next
		queue_redraw()


func _draw() -> void:
	var t := _frame / 16.0
	var step := sin(stride) if not air else -0.35
	var squash_now := squash + sin(t * 4) * 0.018 - absf(step) * 0.065
	var h := height * (1.0 - squash_now)
	var offset := height * (0.079 * absf(step) - 0.055)
	if not air:
		draw_set_transform(Vector2.ZERO, 0, Vector2(1, 0.23))
		draw_circle(Vector2.ZERO, height * (0.33 + squash_now * 0.2), Color("36212e67"), true, -1, true)
		draw_set_transform(Vector2.ZERO)
	var pose := Vector2(0, -h * 0.5 - offset)
	var angle := step * 0.113 + 0.021 * cos(t * 3.0)
	var art := ROOK if guest else WICK
	var extent := art.get_size() * h / art.get_height()
	extent.x *= 1 + squash_now * 1.62
	draw_set_transform(pose, angle, Vector2(face, 1))
	draw_texture_rect(art, Rect2(-extent * 0.5, extent), false)
	draw_set_transform(Vector2.ZERO)
	if guest:
		return
	for i in 3:
		var age := fposmod(t * 1.27 + i * 0.31, 1.0)
		var drift := Vector2(sin(t * 6 + i * 5.1) * 0.088, -0.89 - 0.25 * age)
		draw_circle(drift * height, height * (1.0 - age) * 0.024,
			Ink.GOLD if i < 2 else Ink.VERMILION, true, -1, true)
