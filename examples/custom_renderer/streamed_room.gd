# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Two independent lifetimes. A monster needs ground without any of the
## masonry, lights, ropes or scene decorations the player sees.

const Ink := preload("../shared/ink.gd")
const TILE := 64

@onready var scenery: EdgarLoadableRenderer2D = $Scenery
@onready var solids: EdgarLoadableRenderer2D = $Solids

var area: Rect2i
var _floor: TileMapPattern
var _ropes: TileMapPattern


func build(rect: Rect2i, renderer: EdgarRenderer2D, terrain: TileMapLayer, details: TileMapLayer,
		spawn: Vector2, relics: Node2D) -> void:
	area = rect
	var cells: Array[Vector2i] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			cells.append(Vector2i(x, y))
	_floor = terrain.get_pattern(cells)
	_ropes = details.get_pattern(cells)
	scenery.bounds = Rect2(area.position * TILE, area.size * TILE)
	solids.bounds = scenery.bounds
	solids.interest_policy = _needs_floor
	solids.content_loaded.connect(_add_floor)
	solids.content_unloaded.connect(queue_redraw)
	scenery.content_loaded.connect(_decorate.bind(renderer, spawn))
	scenery.content_loaded.connect(relics.show.unbind(1))
	scenery.content_unloaded.connect(relics.hide)
	scenery.content_unloaded.connect(queue_redraw)


func refresh(player: PackedVector2Array, bodies: PackedVector2Array, delta: float) -> void:
	# Grace periods advance with the simulation, including when a camera
	# runs at a different rate or the example menu pauses the world.
	scenery.refresh_for_positions(player)
	scenery.advance_unload(delta)
	solids.refresh_for_positions(bodies)
	solids.advance_unload(delta)


func _needs_floor(_chunk: EdgarLoadableRenderer2D, hits: int) -> bool:
	return hits != 0 or scenery.is_loaded()


func _add_floor(layer: TileMapLayer) -> void:
	layer.set_pattern(area.position, _floor)
	# A movement tick may immediately follow a spawn or teleport.
	layer.update_internals()
	queue_redraw()


func _decorate(root: Node2D, renderer: EdgarRenderer2D, spawn: Vector2) -> void:
	var layer: TileMapLayer = root.get_node("Terrain")
	layer.set_pattern(area.position, _floor)
	root.get_node("Details").set_pattern(area.position, _ropes)
	root.get_node("Dressing").build(renderer, layer, false, spawn, area)
	root.get_node("Masonry").read(layer, false)
	queue_redraw()


func _draw() -> void:
	if not is_node_ready() or scenery.is_loaded():
		return
	var box := solids.bounds
	if not solids.is_loaded():
		draw_rect(box, Color(Ink.NIGHT, 0.32))
		for edge in [box.position.y, box.end.y]:
			draw_dashed_line(Vector2(box.position.x, edge), Vector2(box.end.x, edge), Color(Ink.BONE, 0.5), 5, 29)
		return
	# Sketch the actual loaded collision layer, including one-way platforms.
	var layer: TileMapLayer = solids.payload
	for cell in layer.get_used_cells():
		var p := Vector2(cell * TILE)
		var plank := layer.get_cell_atlas_coords(cell) == Vector2i(1, 0)
		var height := 23 if plank else TILE
		draw_rect(Rect2(p, Vector2(TILE, height)), Color(Ink.NIGHT, 0.8))
		draw_line(p + Vector2(2, height - 2), p + Vector2(27, 2), Color(Ink.MINT, 0.32), 3.6, true)
		if layer.get_cell_source_id(cell + Vector2i.UP) == -1:
			draw_line(p, p + Vector2(TILE, 0), Ink.NIGHT, 14)
			draw_line(p, p + Vector2(TILE, 0), Ink.GOLD if plank else Ink.MINT, 7)
