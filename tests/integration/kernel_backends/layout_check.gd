extends RefCounted
## Independent check of the public A-H-B result. Only identity transforms are allowed.

const NEIGHBORS := {"A": ["H"], "H": ["A", "B"], "B": ["H"]}


static func problem(layout: Dictionary) -> String:
	if not layout.get("rooms") is Array or layout.rooms.size() != 3:
		return "room count"
	var boxes := {}
	var doors := {}
	for room: Dictionary in layout.rooms:
		var id: String = room.room
		if not NEIGHBORS.has(id) or boxes.has(id):
			return "room identity"
		var hall := id == "H"
		var width := 2 if hall else 4
		var choices := ["passage"] if hall else ["amber", "blue"]
		if room.template not in choices or not room.is_corridor is bool or room.is_corridor != hall \
				or not room.transformation is int or room.transformation != 0:
			return "room definition"
		if not room.position is Vector2 or not room.position.is_finite() or room.position != room.position.floor():
			return "position"
		var corners := [Vector2.ZERO, Vector2(width, 0), Vector2(width, 3), Vector2(0, 3)]
		if not room.outline is Array or room.outline.size() != 4:
			return "outline"
		for i in 4:
			var point: Variant = room.outline[i]
			if not point is Vector2 or not corners.has(point):
				return "corner"
			corners.erase(point)
			if i > 0 and point.x != room.outline[i - 1].x and point.y != room.outline[i - 1].y:
				return "diagonal"
		var box := Rect2(room.position, Vector2(width, 3))
		for other: Rect2 in boxes.values():
			if box.intersects(other):
				return "overlap"
		boxes[id] = box
		var missing: Array = NEIGHBORS[id].duplicate()
		var sides := []
		for door: Dictionary in room.doors:
			if door.from_room != id or not missing.has(door.to_room):
				return "edge"
			missing.erase(door.to_room)
			var a: Variant = door.door_line.from
			var b: Variant = door.door_line.to
			if not a is Vector2 or not b is Vector2 or a.x != b.x or a.x not in [0.0, float(width)] \
					or a.x in sides or minf(a.y, b.y) != 1 or maxf(a.y, b.y) != 2:
				return "local door"
			sides.append(a.x)
			# Every legal segment has unit height. Compare its world start and outer normal.
			doors[id + door.to_room] = [room.position + Vector2(a.x, 1), -1 if a.x == 0 else 1]
		if not missing.is_empty():
			return "missing door"
	for id in ["A", "B"]:
		var left: Array = doors[id + "H"]
		var right: Array = doors["H" + id]
		if left[0] != right[0] or left[1] != -right[1]:
			return "world door"
	return ""
