# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const InkBatch := preload("ink_batch.gd")
const Ink := preload("ink.gd")


func _draw() -> void:
	draw_rect(Rect2(-48, -48, 1376, 816), Ink.NIGHT)
	var batch := InkBatch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 58192
	for i in 2100:
		var p := Vector2(rng.randf_range(0, 1280), rng.randf_range(0, 720))
		var delta := Vector2(1, -0.3).rotated(rng.randf_range(-0.8, 0.8)) * rng.randf_range(1, 6)
		var color := Color("c4a58f12") if i % 4 == 0 else Color("09091840")
		batch.line(p, p + delta, color, rng.randf_range(1, 2.7))
	for i in 62:
		var p := Vector2(rng.randf_range(0, 1280), rng.randf_range(95, 630))
		for j in rng.randi_range(3, 9):
			var q := p + Vector2(j * 5, rng.randf_range(-4, 4))
			batch.line(q, q + Vector2(9, -11), Color("17131a63"), 2)
	batch.flush(self)
