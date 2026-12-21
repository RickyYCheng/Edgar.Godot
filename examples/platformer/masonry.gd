# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Strokes cross tile boundaries. The platforms still collide per tile.

const InkBatch := preload("../shared/ink_batch.gd")
const Ink := preload("../shared/ink.gd")
const ROOT := preload("../art/root.svg")
const ORE := preload("../art/copper.svg")
const IVY := preload("../art/ivy.svg")
const TILE := 64

var _ground: TileMapLayer
var _mine := false


func read(layer: TileMapLayer, mine: bool) -> void:
	_ground = layer
	_mine = mine
	queue_redraw()


func _draw() -> void:
	if not _ground:
		return
	var ink := InkBatch.new()
	for cell in _ground.get_used_cells():
		var start := Vector2(cell * TILE)
		if _wood(cell):
			if not _wood(cell + Vector2i.LEFT):
				var length := 1
				while _wood(cell + Vector2i(length, 0)):
					length += 1
				_plank(ink, start, length, hash(cell))
			continue
		var noise := posmod(hash(Vector3i(cell.x * 31, cell.y * 47, cell.x * cell.y)), 37)
		var edge := _ground.get_cell_source_id(cell + Vector2i.UP) == -1
		if edge:
			if noise % 6 == 1:
				ink.flush(self)
				Ink.stamp(self, ROOT, start + Vector2(36, 82), 128, -0.06, Color("deae9a") if _mine else Color.WHITE)
			elif noise % 7 == 0:
				ink.flush(self)
				Ink.stamp(self, IVY, start + Vector2(28, 45), 76, 0.18, Color("d0a48e") if _mine else Color.WHITE)
		else:
			var tint := Color("211923")
			tint.a = 0.18 + (noise % 5) * 0.055
			ink.box(start, Vector2(TILE, TILE), tint)
			if _mine and noise % 16 == 1:
				ink.flush(self)
				Ink.stamp(self, ORE, start + Vector2(36, 26), 46, sin(noise), Color("d8a376"))
			elif noise % 6 == 3:
				var p := start + Vector2(5, -21)
				var points := PackedVector2Array([p, p + Vector2(26, 31), p + Vector2(16, 36), p + Vector2(44, 66)])
				ink.stroke(points, Ink.INK, 6)
				ink.line(points[1], points[1] + Vector2(20, 6), Ink.INK, 4)
		if _ground.get_cell_source_id(cell + Vector2i.LEFT) == -1:
			ink.line(start, start + Vector2(noise % 6 - 3, 66), Ink.INK, 8.5)
		if _ground.get_cell_source_id(cell + Vector2i.RIGHT) == -1:
			ink.line(start + Vector2(64, 0), start + Vector2(64 + noise % 5, 66), Ink.INK, 9)
	ink.flush(self)


func _wood(cell: Vector2i) -> bool:
	return _ground.get_cell_atlas_coords(cell) == Vector2i(1, 0)


func _plank(ink: InkBatch, start: Vector2, tiles: int, noise: int) -> void:
	var span := tiles * TILE
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in range(tiles * 2 + 1):
		var p := start + Vector2(i * 32, sin(i * 0.7 + noise) * 2)
		top.append(p - Vector2(0, 1.5))
		bottom.append(p + Vector2(0, 23 + i % 3))
	ink.stroke(top, Ink.INK, 5)
	ink.stroke(bottom, Ink.INK, 5)
	for i in tiles:
		var p := start + Vector2(i * TILE, 0)
		ink.line(p + Vector2(4, 6), p + Vector2(59, 6 + (i % 2) * 2), Color("fbe39b"), 4.5)
	for edge in [start, start + Vector2(span - 15, 0)]:
		ink.line(edge + Vector2(7, -4), edge + Vector2(10, 26), Ink.INK, 14)
		ink.line(edge + Vector2(7, -3), edge + Vector2(10, 25), Color("8f7661"), 7.5)
		ink.dot(edge + Vector2(8, 7), 3.5, Ink.INK)
