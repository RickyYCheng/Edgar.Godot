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


# Compare the walkable map on join, independent of template paths, backend
# and the order in which rooms were returned.
func layout_stamp() -> int:
	var cells := floor_map.cells.keys()
	cells.sort()
	var layout := [entry, exit, keys]
	for point: Vector2i in cells:
		var edges := int(floor_map.can_step(point, point + Vector2i.RIGHT)) \
				| (int(floor_map.can_step(point, point + Vector2i.DOWN)) << 1)
		layout.append(point)
		layout.append(floor_map.room_at(point))
		layout.append(edges | (int(obstacles.has(point)) << 2))
	return hash(layout)


static func pixel(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE


func outline(id: String) -> PackedVector2Array:
	var room := floor_map.rooms[id]
	var local := EdgarRoomTransform2D.bounds(room.outline).get_center()
	var base := Vector2(centers[id] - local) * TILE
	var points := PackedVector2Array()
	for point in room.outline:
		points.append(base + point * TILE)
	return points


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
	var wall := func(cell: Vector2i) -> bool:
		return not floor_map.cells.has(cell + origin) or obstacles.has(cell + origin)
	field.batch_update(func(grid: EdgarFogGrid):
		grid.begin_visibility_pass()
		for cell in observers:
			grid.reveal_sight(cell - origin, radius, wall)
	)
