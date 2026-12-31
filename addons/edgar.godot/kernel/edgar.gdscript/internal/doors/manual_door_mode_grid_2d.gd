extends "door_mode_grid_2d.gd"

const DoorGrid2D := preload("door_grid_2d.gd")
const DoorType := preload("door_type.gd")
const OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

var doors: Array[DoorGrid2D] = []
var door_lines: Array[DoorLineGrid2D] = []
var _invalid := false

func _init(entries: Array) -> void:
	for entry: Variant in entries:
		if entry is DoorGrid2D:
			doors.append(entry)
		elif entry is DoorLineGrid2D:
			door_lines.append(entry)
		else:
			_invalid = true

func get_doors(room_shape: PolygonGrid2D) -> Array[DoorLineGrid2D]:
	error = ""
	if _invalid or (not doors.is_empty() and not door_lines.is_empty()):
		error = "Specify either doors or door lines."
		return []
	var sides := room_shape.get_lines()
	var result: Array[DoorLineGrid2D] = []
	var seen: Array[OrthogonalLineGrid2D] = []
	for door in doors:
		var span := OrthogonalLineGrid2D.new(door.from, door.to)
		if not span.is_valid or door.type < 0 or door.type > DoorType.EXIT:
			error = "Invalid door."
			return []
		for i in seen.size():
			if door.socket == doors[i].socket and span.get_normalized().equals(seen[i]):
				error = "Duplicate door position."
				return []
		seen.append(span.get_normalized())
		var start := OrthogonalLineGrid2D.new(span.from, span.from, span.get_direction())
		if not _append(result, sides, DoorLineGrid2D.new(start, span.length, door.socket, door.type)):
			return []
	for i in door_lines.size():
		var entry := door_lines[i]
		if entry.line == null or not entry.line.is_valid or entry.length < 0 or entry.type < 0 or entry.type > DoorType.EXIT:
			error = "Invalid door line."
			return []
		for j in i:
			var other := door_lines[j]
			if other.length == entry.length and other.door_socket == entry.door_socket and other.line.intersection(entry.line):
				error = "Duplicate door position."
				return []
		if not _append(result, sides, entry):
			return []
	return result

func _append(result: Array[DoorLineGrid2D], sides: Array[OrthogonalLineGrid2D], entry: DoorLineGrid2D) -> bool:
	var starts := entry.line
	var step := starts.get_direction_vector()
	if step == Vector2i.ZERO and entry.length > 0:
		error = "A single start for a nonzero door needs a direction."
		return false
	var end := starts.to + step * entry.length
	var found := false
	for side in sides:
		if side.contains(starts.from) < 0 or side.contains(starts.to) < 0 or side.contains(end) < 0:
			continue
		var forward := side.get_direction_vector()
		if step != Vector2i.ZERO and step.abs() != forward.abs():
			continue
		var start := starts.from if step == forward else end
		var normalized := OrthogonalLineGrid2D.new(start, start + forward * starts.length, side.get_direction())
		result.append(DoorLineGrid2D.new(normalized, entry.length, entry.door_socket, entry.type))
		found = true
	if not found:
		error = "Door line outside of outline."
	return found
