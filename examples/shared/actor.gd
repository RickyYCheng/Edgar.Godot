# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Feet are at the origin. The same cutout works in either projection.

const Ink := preload("ink.gd")
const WICK := preload("../art/wick.svg")
const ROOK := preload("../art/rook.svg")
const DUST := preload("../art/dust.svg")

var guest := false
var height := 132.0
var face := 1
var stride := 0.0
var air := false
var squash := 0.0
var _frame := 0
var _clock := 0.0
var _impact := 0.0
var _origin := Vector2.ZERO
var _age := 1.0


func kick_dust(strength: float) -> void:
	_origin = global_position
	_impact = strength
	_age = 0.0 if strength > 0 else 1.0
	queue_redraw()


func _process(delta: float) -> void:
	_clock += delta
	squash = move_toward(squash, 0.0, delta * 1.8)
	var next := floori(_clock * 16.0)
	if _age < 1.0:
		_age = minf(1.0, _age + delta * 3.7)
		queue_redraw()
	if _frame != next or stride != 0 or squash != 0:
		_frame = next
		queue_redraw()


func _draw() -> void:
	if _age < 1.0:
		_dust()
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


func _dust() -> void:
	var start := to_local(_origin)
	var spread := (1.0 - (1.0 - _age) ** 2) * _impact
	var size := height * 0.28 * _impact * (1.0 - _age ** 2)
	for side in [-1, 1]:
		var at := start + Vector2(side * (0.23 + spread * 0.55), -0.09 - 0.09 * _age) * height
		Ink.stamp(self, DUST, at, size, side * _age * 0.3, Color.WHITE, side > 0)
		var tip := at + Vector2(side * size * 0.56, -size * 0.86)
		draw_line(tip, tip + Vector2(side, -0.62) * size * 0.47, Ink.BONE, size * 0.14, true)
