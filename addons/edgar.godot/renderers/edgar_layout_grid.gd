# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarLayoutGrid
extends RefCounted
## Index a generated layout by its actual floor cells. Touching rooms are
## connected only along the door segments supplied by the generator.

const STEPS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var bounds := Rect2i()
var rooms: Dictionary[String, Dictionary] = {}
var cells: Dictionary[Vector2i, String] = {}
var _crossings: Dictionary[Vector2i, Array] = {}
var _offset := Vector2i.ZERO


static func from_layout(layout: Dictionary, offset := Vector2i.ZERO) -> EdgarLayoutGrid:
	if not layout.get("rooms") is Array:
		return null
	var grid := EdgarLayoutGrid.new()
	grid._offset = offset
	for room in layout.rooms:
		if not room is Dictionary or not room.get("room") is String or not room.get("doors", []) is Array:
			return null
		var id: String = room.room
		if id.is_empty() or grid.rooms.has(id):
			return null
		grid.rooms[id] = room
		var area := room_cells(room, offset)
		if area.is_empty():
			return null
		for cell in area:
			if grid.cells.has(cell):
				return null
			var tile := Rect2i(cell, Vector2i.ONE)
			grid.bounds = grid.bounds.merge(tile) if grid.bounds.has_area() else tile
			grid.cells[cell] = id
	if grid.cells.is_empty():
		return null
	for room in grid.rooms.values():
		for door in room.get("doors", []):
			if not door is Dictionary or not grid._add_door(room, door):
				return null
	for start in grid._crossings:
		for end in grid._crossings[start]:
			if not grid.can_step(end, start):
				return null
	return grid


static func room_cells(room: Dictionary, offset := Vector2i.ZERO) -> Array[Vector2i]:
	if not EdgarRoomTransform2D.is_grid_point(room.get("position")):
		return []
	var position := Vector2(room.position) + Vector2(offset)
	var points := Transform2D(0, position) * EdgarRoomTransform2D.outline(room.get("outline"))
	var box := EdgarRoomTransform2D.bounds(points)
	var floor_cells: Array[Vector2i] = []
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
				floor_cells.append(Vector2i(x, y))
	return floor_cells


func _add_door(room: Dictionary, door: Dictionary) -> bool:
	if door.get("from_room") != room.room or not door.get("to_room") is String \
			or door.to_room == room.room or not rooms.has(door.to_room):
		return false
	if not door.get("door_line") is Dictionary \
			or not EdgarRoomTransform2D.is_grid_point(door.door_line.get("from")) \
			or not EdgarRoomTransform2D.is_grid_point(door.door_line.get("to")):
		return false
	var origin := Vector2i(room.position) + _offset
	var a := origin + Vector2i(door.door_line.from)
	var b := origin + Vector2i(door.door_line.to)
	if a == b or (a.x != b.x and a.y != b.y):
		return false
	var step := (b - a).abs().sign()
	var normal := Vector2i(step.y, step.x)
	var point := a.min(b)
	while point != a.max(b):
		var inside := point
		var outside := point - normal
		if room_at(inside) != room.room:
			inside = point - normal
			outside = point
		if room_at(inside) != room.room or room_at(outside) != door.to_room:
			return false
		if not _crossings.has(inside):
			_crossings[inside] = []
		_crossings[inside].append(outside)
		point += step
	return true


func room_at(cell: Vector2i) -> String:
	return cells.get(cell, "")


## Minimum room hops from any origin, including origins at zero. Connections
## are bidirectional. A corridor and the chamber at its far end share a hop.
## For game-specific rules, return true from blocked(door) to skip a direction.
func rooms_within_hops(origins: PackedStringArray, hops: int, blocked := Callable()) -> Dictionary[String, int]:
	var distance: Dictionary[String, int] = {}
	if hops < 0:
		return distance
	var frontier := PackedStringArray()
	for id in origins:
		if rooms.has(id) and not distance.has(id):
			distance[id] = 0
			frontier.append(id)
	var depth := 0
	while depth < hops and not frontier.is_empty():
		depth += 1
		var next := PackedStringArray()
		var i := 0
		while i < frontier.size():
			var room := rooms[frontier[i]]
			i += 1
			for door in room.get("doors", []):
				var id: String = door.to_room
				if distance.has(id) or (blocked.is_valid() and blocked.call(door)):
					continue
				distance[id] = depth
				if rooms[id].get("is_corridor", false):
					frontier.append(id)
				else:
					next.append(id)
		frontier = next
	return distance


func can_step(start: Vector2i, to: Vector2i) -> bool:
	if start.distance_squared_to(to) != 1 or not cells.has(start) or not cells.has(to):
		return false
	return cells[start] == cells[to] or (_crossings.has(start) and to in _crossings[start])


## Returns a cardinal path including both endpoints. Override can_step or
## provide a per-query blocker for locked doors and occupied cells.
func path(start: Vector2i, goal: Vector2i, blocked := Callable()) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not cells.has(start) or not cells.has(goal):
		return result
	var queue: Array[Vector2i] = [start]
	var previous := {start: start}
	var i := 0
	while i < queue.size():
		var at := queue[i]
		i += 1
		if at == goal:
			while at != start:
				result.append(at)
				at = previous[at]
			result.append(start)
			result.reverse()
			break
		for step: Vector2i in STEPS:
			var next := at + step
			if previous.has(next) or not can_step(at, next):
				continue
			if blocked.is_valid() and blocked.call(next):
				continue
			previous[next] = at
			queue.append(next)
	return result
