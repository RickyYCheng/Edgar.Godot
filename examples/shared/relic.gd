# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Ink := preload("ink.gd")
const GATE := preload("../art/gate.svg")
const EXIT := preload("../art/exit.svg")
const KEY := preload("../art/key.svg")

var gate := false
var unlocked := false
var height := 118.0
var _phase := 0.0
var _frame := 0


func _process(delta: float) -> void:
	_phase += delta
	var next := floori(_phase * 16.0)
	if _frame != next and visible:
		_frame = next
		queue_redraw()


func _draw() -> void:
	var t := _frame / 16.0 + position.x * 0.007
	draw_set_transform(Vector2.ZERO, 0, Vector2(1, 0.24))
	draw_circle(Vector2.ZERO, height * (0.49 if gate else 0.34), Color("35202e57"), true, -1, true)
	draw_set_transform(Vector2.ZERO)
	if gate:
		Ink.stamp(self, EXIT if unlocked else GATE, Vector2(0, -height * 0.44), height)
		if unlocked:
			for i in 4:
				var v := Vector2(sin(i * 8.7) * 0.44, -fposmod(t * 0.7 + i * 0.41, 1.0))
				Ink.star(self, v * height, 10, Ink.MINT)
		return
	var p := Vector2(0, -height * (0.58 + 0.075 * sin(t * 4.1)))
	for i in 7:
		var dir := Vector2.from_angle(i * TAU / 7 + 0.08 * sin(t * 3.2))
		var span := (0.68 + 0.12 * sin(i * 11.1 + t * 4.3)) * height
		draw_line(p + dir * span * 0.84, p + dir * span, Color("b86830"), height * 0.036, true)
	Ink.stamp(self, KEY, p, height, sin(t * 3.2) * 0.12)
	Ink.star(self, p + Vector2(0.32, -0.32) * height, (0.12 + 0.07 * sin(t * 7.6)) * height, Color("fff9c9"))


func collect() -> void:
	var burst := Node2D.new()
	burst.position = position - Vector2(0, height * 0.5)
	get_parent().add_child(burst)
	var extent := height
	burst.draw.connect(func():
		var t := float(burst.get_meta("time", 0.0))
		for i in 13:
			var dir := Vector2.from_angle(i * TAU / 13)
			var at := dir * (0.28 + 1.1 * t) * extent
			at.y += (t * t - 0.6 * t) * extent
			Ink.star(burst, at, extent * (1 - t) * 0.24, [Ink.GOLD, Ink.VERMILION, Ink.BONE][i % 3])
	)
	var pop := burst.create_tween()
	pop.tween_method(func(t: float):
		burst.set_meta("time", t)
		burst.queue_redraw(), 0.0, 1.0, 0.42).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	pop.tween_callback(burst.queue_free)
	hide()
