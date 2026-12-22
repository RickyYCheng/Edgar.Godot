# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## A moving strip of the mine. Only the miniature is fogged. Its brush uses
## world coordinates and records travel even when the chart is folded away.

const Ink := preload("../shared/ink.gd")
const FRAME := preload("../art/survey.svg")
const PANEL := Rect2(23, 18, 238, 84)
const KEY := preload("../art/key.svg")
const EXIT := preload("../art/exit.svg")
const CELL := 7.0
const DARK := Color("1e1921")

@onready var veil := EdgarFogOfWar2D.new()
var brush: EdgarFogBrush
@onready var _map := Node2D.new()
@onready var _pin := Node2D.new()
var _terrain: TileMapLayer
var _ladders: Array[Vector3i]
var _previous := Vector2.INF
var _tile: float
var _keys := PackedVector2Array()
var _exit := Vector2.INF


func _ready() -> void:
	var window := Control.new()
	window.position = PANEL.position
	window.size = PANEL.size
	window.clip_contents = true
	window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(window)
	window.add_child(_map)
	_map.draw.connect(_draw_terrain)
	veil.centered = false
	veil.tile_size = 1
	veil.fog_color = DARK
	veil.explored_opacity = 0.5
	_map.add_child(veil)
	_pin.draw.connect(_draw_pin)
	_map.add_child(_pin)
	var rim := Sprite2D.new()
	rim.texture = FRAME
	rim.scale = Vector2.ONE * 0.5
	rim.centered = false
	add_child(rim)


func rebuild(layer: TileMapLayer, ladders: Array[Vector3i], area: Rect2) -> void:
	_terrain = layer
	_ladders = ladders
	_tile = layer.tile_set.tile_size.x
	_previous = Vector2.INF
	# Two mask samples per tile keep the brush round at this zoom.
	var field := EdgarFogGrid.new(Vector2i((area.size * (2.0 / _tile)).ceil()))
	brush = EdgarFogBrush.new(field, area)
	veil.field = field
	veil.scale = area.size * (CELL / _tile) / Vector2(field.size)
	_map.queue_redraw()


func mark(keys: PackedVector2Array, exit: Vector2) -> void:
	_keys = keys
	_exit = exit
	_map.queue_redraw()


func track(point: Vector2) -> void:
	if _previous == point:
		return
	var radius := _tile * 13.25
	brush.field.begin_visibility_pass()
	if _previous.is_finite() and _previous.distance_to(point) < _tile * 3.0:
		brush.paint_stroke(_previous, point, radius, EdgarFogGrid.State.EXPLORED)
	brush.paint_circle(point, radius)
	_previous = point
	_pin.position = (point - brush.bounds.position) * (CELL / _tile)
	var extent := brush.bounds.size * (CELL / _tile)
	_map.position = (0.5 * PANEL.size - _pin.position).clamp((PANEL.size - extent).min(Vector2.ZERO), Vector2.ZERO)


func _draw() -> void:
	draw_rect(PANEL.grow(1), DARK)


func _draw_terrain() -> void:
	if not brush:
		return
	var corner := brush.bounds.position / _tile
	var extent := brush.bounds.size * (CELL / _tile)
	_map.draw_rect(Rect2(Vector2.ZERO, extent), Color("684b42"))
	for i in range(7, int(extent.x), 14):
		for j in range(7, int(extent.y), 14):
			_map.draw_rect(Rect2(i, j, 1.3, 1.3), Color("b9946f"))
	for cell in _terrain.get_used_cells():
		var at := (Vector2(cell) - corner) * CELL
		if _terrain.get_cell_atlas_coords(cell) == Vector2i(1, 0):
			_map.draw_line(at, at + Vector2(CELL, 0), Ink.GOLD, 2.5, true)
		else:
			_map.draw_rect(Rect2(at, Vector2.ONE * CELL), Color("332630"))
			if _terrain.get_cell_source_id(cell + Vector2i.UP) < 0:
				_map.draw_line(at, at + Vector2(CELL, 0), Ink.BONE, 2.6, true)
	for rail in _ladders:
		var at := (Vector2(rail.x + 0.5, rail.y) - corner) * CELL
		var end := at + Vector2.DOWN * (rail.z - rail.y) * CELL
		for x in [-1.8, 1.8]:
			_map.draw_line(at + Vector2(x, 0), end + Vector2(x, 0), Ink.MINT, 1.2, true)
		for i in rail.z - rail.y:
			var center := at + Vector2.DOWN * (i + 0.5) * CELL
			_map.draw_line(center - Vector2(2, 0), center + Vector2(2, 0), Ink.MINT, 1.4, true)
	for key in _keys:
		Ink.stamp(_map, KEY, (key / _tile - corner) * CELL - Vector2(0, 8), 13.5)
	if _exit.is_finite():
		Ink.stamp(_map, EXIT, (_exit / _tile - corner) * CELL - Vector2(0, 8), 17.0)


func _draw_pin() -> void:
	Ink.dot(_pin, Vector2.ZERO, 5.8, Ink.INK)
	Ink.dot(_pin, Vector2.ZERO, 4.3, Ink.VERMILION)
	Ink.dot(_pin, Vector2(0, -0.7), 2.1, Ink.BONE)
