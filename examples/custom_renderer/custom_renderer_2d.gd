# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends EdgarRenderer2D
## Read the same col layer twice. Keep collision surfaces in Terrain and
## split out the ropes and object markers in Details.

const BLOCK := Vector2i(0, 0)
const PLANK := Vector2i(1, 0)
const ROPE := Vector2i(2, 0)
const KEY := Vector2i(5, 0)
const LIGHT := Vector2i(6, 0)
const PROP := Vector2i(7, 0)

var keys: Array[Vector2i] = []
var lights: Array[Vector2i] = []
var props: Array[Vector2i] = []
var ladders: Array[Vector3i] = []


func _post_process(layer: TileMapLayer, _source: String) -> void:
	if layer.get_meta("details", false):
		_extract(layer)
		return
	var solid := {}
	for cell in layer.get_used_cells_by_id(0, BLOCK):
		solid[cell] = true
	for cell: Vector2i in solid:
		var top := not solid.has(cell + Vector2i.UP)
		var variant := posmod(hash(Vector3i(cell.x, cell.y, seed)), 7)
		var tile := variant % 2
		if top:
			tile = 2 + variant % 2 if variant > 2 else 4 + variant % 2
		layer.set_cell(cell, 0, Vector2i(tile, 1))


func _extract(layer: TileMapLayer) -> void:
	keys = layer.get_used_cells_by_id(0, KEY)
	lights = layer.get_used_cells_by_id(0, LIGHT)
	props = layer.get_used_cells_by_id(0, PROP)
	for cell in keys + lights + props:
		layer.erase_cell(cell)
	ladders.clear()
	for cell in layer.get_used_cells_by_id(0, ROPE):
		if layer.get_cell_atlas_coords(cell + Vector2i.UP) == ROPE:
			continue
		var foot := cell
		while layer.get_cell_atlas_coords(foot) == ROPE:
			foot += Vector2i.DOWN
		ladders.append(Vector3i(cell.x, cell.y - 1, foot.y))
		# Extend the rails up to the lip. The crossed plank still collides
		# on its own layer when approached from above.
		layer.set_cell(cell + Vector2i.UP, 0, ROPE)


## The Tiled limit template traces the inner ring before the outer ring.
func get_room_cells(room: Dictionary) -> Array[Vector2i]:
	var outline := PackedVector2Array(room.outline)
	var end := outline.find(outline[0], 1)
	if end > 2:
		room = room.duplicate()
		room.outline = outline.slice(0, end)
	return EdgarLayoutGrid.room_cells(room, cell_offset())
