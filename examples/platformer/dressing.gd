# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Background supports, foliage and light sources use the authored marker
## tiles and the final positions of the real exposed surfaces.

const InkBatch := preload("../shared/ink_batch.gd")
const Ink := preload("../shared/ink.gd")
const TORCH := preload("../art/torch.svg")
const CHAIN := preload("../art/chain.svg")
const BANNER := preload("../art/banner.svg")
const MOSS := preload("../art/ivy.svg")
const MUSHROOM := preload("../art/toadstools.svg")
const FIR := preload("../art/fir.svg")
const CRYSTAL := preload("../art/crystal.svg")
const CART := preload("../art/drill.svg")
const BONES := preload("../art/bones.svg")
const BRICK := Color("211d24")
const TILE := 64
var _mine := false
var _terrain: TileMapLayer
var _lights: Array[Vector2i] = []
var _props: Array[Vector2i] = []
var _joints: Array[Vector2i] = []
var _start := Vector2.INF
var _glow := GradientTexture2D.new()


func build(renderer: EdgarRenderer2D, layer: TileMapLayer, mine: bool, spawn: Vector2, area := Rect2i()) -> void:
	_terrain = layer
	_mine = mine
	var included := func(cell: Vector2i) -> bool: return not area.has_area() or area.has_point(cell)
	_lights = renderer.lights.filter(included)
	_props = renderer.props.filter(included)
	_start = spawn if included.call(Vector2i((spawn / TILE).floor())) else Vector2.INF
	_joints.clear()
	for room in renderer.layout.rooms:
		for door in room.doors:
			var end := Vector2i(Vector2(door.door_line.from).max(door.door_line.to))
			var point: Vector2i = Vector2i(room.position) + end + renderer.cell_offset()
			if included.call(point) and point not in _joints:
				_joints.append(point)
	if not _glow.gradient:
		var tint := Gradient.new()
		tint.colors = PackedColorArray([Color("ffbd4c88"), Color("ff874400")])
		_glow.gradient = tint
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(0.5, 0.0)
		_glow.width = 192
		_glow.height = 192
	_terrain.modulate = Color("ffcfae" if mine else "ffffff")
	queue_redraw()


func _draw() -> void:
	if not _terrain:
		return
	var ink := InkBatch.new()
	var lowest := {}
	for cell in _terrain.get_used_cells():
		var at := Vector2(cell * TILE)
		var variant := posmod(hash(cell), 12)
		if _terrain.get_cell_atlas_coords(cell).y == 0:
			_support(ink, cell, at)
			continue
		if not lowest.has(cell.x) or lowest[cell.x] < cell.y:
			lowest[cell.x] = cell.y
		if _terrain.get_cell_source_id(cell + Vector2i.UP) == -1:
			_grass(ink, at, variant)
	for x in lowest:
		var p := Vector2(x, lowest[x] + 1) * TILE
		var tone := Color("231b25") if _mine else Color("272432")
		ink.box(p, Vector2(TILE + 2, 36 * TILE), tone)
		for j in 5:
			var a := p + Vector2(10 + j * 13, 4 + abs((x * 53 + j * 19) % 32))
			var length := 18 + posmod(hash(Vector2i(x, j)), 48)
			ink.line(a, a + Vector2(-length * 0.42, length), Color("18151e"), 5)
	ink.flush(self)
	for point in _joints:
		_arch(Vector2(point * TILE))
	for cell in _props:
		var here := _foot(cell)
		var variant := posmod(hash(cell), 3)
		var object: Texture2D = [MUSHROOM, FIR, MOSS][variant]
		var h: int = [70, 154, 85][variant]
		if _mine:
			object = [CRYSTAL, CART, BONES][variant]
			h = [106, 112, 40][variant]
		var extent := minf(h, _clearance(cell))
		Ink.stamp(self, object, here - Vector2(0, extent * 0.43), extent, -0.07)
	for cell in _lights:
		_brazier(_foot(cell), minf(1.0, _clearance(cell) / 156.0))
	if _start.is_finite():
		_bollard(_start - Vector2(66, 0), 137, 232)
		_bollard(_start - Vector2(119, 0), 96, 206)


func _foot(cell: Vector2i) -> Vector2:
	return Vector2(cell * TILE) + Vector2(TILE * 0.5, TILE)


func _clearance(cell: Vector2i) -> float:
	for above in range(1, 3):
		if _terrain.get_cell_source_id(cell + Vector2i.UP * above) >= 0:
			return (above + 1) * TILE - 36
	return 3 * TILE


func _support(ink: InkBatch, cell: Vector2i, at: Vector2) -> void:
	for dir in [-1, 1]:
		if _terrain.get_cell_atlas_coords(cell + Vector2i(dir, 0)) == Vector2i(1, 0):
			continue
		var p := at + Vector2(32 + dir * 19, 11)
		var t := Vector2(-dir, 0)
		var base := p + Vector2(0, 68)
		ink.line(base, p + t * 63, BRICK, 17)
		ink.line(base, p + t * 63, Color("976045"), 8)
		ink.line(p, base + Vector2(1, 16), BRICK, 23)
		ink.line(p, base + Vector2(0, 13), Color("764938"), 13)
		ink.line(p + Vector2(2, 21), base, Color("bd8054"), 3.5)
		ink.dot(base - Vector2(0, 10), 4, Color("ebac62"))


func _grass(ink: InkBatch, p: Vector2, variant: int) -> void:
	if variant % 3 == 0:
		return
	for i in (variant % 5) + 1:
		var start := p + Vector2(6 + i * 10, 6)
		var tip := start + Vector2((variant + 5 * i) % 25 - 13, -16 - (variant * 7 + i * 9) % 26)
		var color := Color("c68057") if _mine else Color("70ad81")
		ink.line(start, tip, BRICK, 9)
		ink.line(start, tip + Vector2(0, 3), color, 3.8)
		if i == 1 and variant % 2:
			ink.dot(tip, 10, BRICK)
			ink.dot(tip, 6, Ink.VERMILION if not _mine else Ink.GOLD)


func _brazier(at: Vector2, factor: float) -> void:
	draw_texture_rect(_glow, Rect2(at - Vector2(142, 264) * factor, Vector2(284, 284) * factor), false)
	draw_line(at, at + Vector2(-5, -71) * factor, Ink.INK, 23 * factor, true)
	draw_line(at, at + Vector2(-5, -71) * factor, Color("916449"), 10 * factor, true)
	Ink.stamp(self, TORCH, at - Vector2(4, 92) * factor, 121 * factor, -0.075)


func _bollard(at: Vector2, extent: float, depth := 0.0) -> void:
	var top := at - Vector2(0, extent)
	draw_line(at + Vector2(0, depth + 5), top, Ink.INK, 39, true)
	draw_line(at + Vector2(0, depth), top, Color("774b3b"), 26, true)
	draw_line(at - Vector2(6, 10), top - Vector2(6, 0), Color("ae7650"), 5, true)
	draw_line(top - Vector2(17, 0), top + Vector2(17, 2), Ink.INK, 11, true)
	draw_line(top - Vector2(10, 2), top + Vector2(12, 0), Color("ecba7a"), 5, true)
	for i in range(2):
		var point := top + Vector2(0, 20 + i * 11)
		draw_line(point - Vector2(22, -3), point + Vector2(22, -2), Ink.INK, 10, true)
		draw_line(point - Vector2(20, -3), point + Vector2(20, -2), Color("d9a263"), 5, true)


func _arch(at: Vector2) -> void:
	for side in [-1, 1]:
		var p := at + Vector2(side * 93, 0)
		_bollard(p, 298)
		draw_line(p + Vector2(0, -192), at - Vector2(0, 285), Ink.INK, 28, true)
		draw_line(p + Vector2(0, -192), at - Vector2(0, 285), Color("71463e"), 15, true)
	draw_line(at + Vector2(-127, -277), at + Vector2(132, -282), BRICK, 41, true)
	draw_line(at + Vector2(-121, -280), at + Vector2(130, -284), Color("915d47"), 26, true)
	Ink.stamp(self, BANNER if not _mine else CHAIN, at - Vector2(0, 217), 143, 0.05)
