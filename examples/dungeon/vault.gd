# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## The simulation runs in cells. Layout, player inputs and a three-bit key
## ring are sufficient to play this game without a scene tree.

const KEY_ROOMS := ["Forge", "Library", "Shrine"]
const TILE := 64
var floor_map: EdgarLayoutGrid
var centers: Dictionary[String, Vector2i] = {}
var keys: Array[Vector2i] = []
var collected := 0
var escaped := false
var entry: Vector2i
var exit: Vector2i
var obstacles: Dictionary[Vector2i, bool] = {}


func _init(layout: Dictionary, offset: Vector2i) -> void:
	floor_map = EdgarLayoutGrid.from_layout(layout, offset)
	for id in floor_map.rooms:
		var room := floor_map.rooms[id]
		centers[id] = EdgarRoomTransform2D.bounds(room.outline, room.position).get_center() + offset
	entry = centers.Entry
	exit = centers.Vault
	for id in KEY_ROOMS:
		if id in centers:
			keys.append(centers[id])
	for id in centers:
		if floor_map.rooms[id].is_corridor:
			continue
		for side in [-1, 1]:
			obstacles[centers[id] + Vector2i(2 * side, -2)] = true


static func pixel(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE


func locked() -> bool:
	return collected != (1 << keys.size()) - 1


func blocked(cell: Vector2i) -> bool:
	return obstacles.has(cell) or (cell == exit and locked())


func step(from: Vector2i, dir: Vector2i) -> Vector2i:
	if escaped or not dir in EdgarLayoutGrid.STEPS:
		return from
	var next := from + dir
	if blocked(next) or not floor_map.can_step(from, next):
		return from
	var index := keys.find(next)
	if index >= 0:
		collected |= 1 << index
	if next == exit:
		escaped = true
	return next


func route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var path := floor_map.path(from, to, blocked)
	if not path.is_empty():
		path.pop_front()
	return path


func update_sight(field: EdgarFogGrid, observers: Array[Vector2i], origin: Vector2i, radius: int) -> void:
	field.begin_visibility_pass()
	var wall := func(cell: Vector2i) -> bool:
		return not floor_map.cells.has(cell + origin) or obstacles.has(cell + origin)
	for cell in observers:
		field.reveal_sight(cell - origin, radius, wall)
