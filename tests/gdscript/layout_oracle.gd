extends RefCounted

const DoorType := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_type.gd")
const LayoutDoorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_door_grid_2d.gd")
const LayoutGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_grid_2d.gd")
const LayoutRoomGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_room_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const TransformationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/transformation_grid_2d.gd")

## Independent ray casting at cell centers; no polygon partition or space queries.
static func cells(room: LayoutRoomGrid2D) -> Array[Vector2i]:
	var occupied: Array[Vector2i] = []
	var points := room.outline.get_points()
	var bounds := room.outline.bounding_rectangle
	for x in range(bounds.a.x, bounds.b.x):
		for y in range(bounds.a.y, bounds.b.y):
			var inside := false
			for i in points.size():
				var a := points[i - 1]
				var b := points[i]
				if a.x == b.x and a.x > x and mini(a.y, b.y) <= y and maxi(a.y, b.y) > y:
					inside = not inside
			if inside:
				occupied.append(Vector2i(x, y) + room.position)
	return occupied

static func allowed(room: LayoutRoomGrid2D, door: LayoutDoorGrid2D) -> bool:
	var template := room.room_template
	var actual := door.door_line
	for run in template.doors.get_doors(template.outline):
		if run.type != door.type or run.door_socket != door.socket or run.length != actual.length:
			continue
		var step := run.line.get_direction_vector()
		for start in run.line.get_points():
			var a := TransformationGrid2D.transform(start, room.transformation)
			var b := TransformationGrid2D.transform(start + step * run.length, room.transformation)
			var direction := TransformationGrid2D.transform(step, room.transformation)
			if room.transformation >= TransformationGrid2D.MIRROR_X:
				if b == actual.from and a == actual.to and -direction == actual.get_direction_vector():
					return true
			elif a == actual.from and b == actual.to and direction == actual.get_direction_vector():
				return true
	return false

static func valid(level: LevelDescriptionGrid2D, layout: LayoutGrid2D) -> bool:
	var graph := level.get_graph()
	var directed := level.get_graph(false, true)
	if not layout or not graph or graph.vertices_count != layout.rooms.size():
		return false
	var owners: Dictionary[Vector2i, LayoutRoomGrid2D] = {}
	var ids: Dictionary = {}
	var gap := level.minimum_room_distance
	for room in layout.rooms:
		if ids.has(room.room) or not graph.has_vertex(room.room):
			return false
		ids[room.room] = true
		var description := level.get_room_description(room.room)
		if description != room.room_description or description.is_corridor != room.is_corridor or not description.room_templates.has(room.room_template):
			return false
		if not room.room_template.allowed_transformations.has(room.transformation) or not room.outline.equals(room.room_template.outline.transform(room.transformation)):
			return false
		for cell in cells(room):
			if owners.has(cell):
				return false
			if gap and not room.is_corridor:
				for x in range(-gap, gap + 1):
					for y in range(-gap, gap + 1):
						var neighbor: LayoutRoomGrid2D = owners.get(cell + Vector2i(x, y))
						if neighbor and neighbor != room and not neighbor.is_corridor and not graph.has_edge(room.room, neighbor.room):
							return false
			owners[cell] = room
		var missing := graph.get_neighbors(room.room)
		for door in room.doors:
			if not is_same(door.from_room, room.room) or not missing.has(door.to_room) or not allowed(room, door):
				return false
			missing.erase(door.to_room)
			var forward := directed.has_edge(room.room, door.to_room)
			if door.type == (DoorType.ENTRANCE if forward else DoorType.EXIT):
				return false
			var adjacent := layout.get_room(door.to_room)
			if not adjacent:
				return false
			var paired := false
			for reverse in adjacent.doors:
				if not is_same(reverse.to_room, room.room):
					continue
				var a := door.door_line.translated(room.position)
				var b := reverse.door_line.translated(adjacent.position)
				if a.from != b.to or a.to != b.from or a.get_direction_vector() != -b.get_direction_vector():
					return false
				if door.socket and not door.socket.is_compatible_with(reverse.socket):
					return false
				paired = true
			if not paired:
				return false
		if not missing.is_empty():
			return false
	for constraint in level.constraints:
		var room := layout.get_room(constraint.room)
		if room.room_template != constraint.room_template or room.transformation != constraint.transformation:
			return false
		if constraint.position != null and room.position != constraint.position:
			return false
	return true

static func signature(layout: LayoutGrid2D) -> Array:
	var result: Array = []
	if layout:
		for room in layout.rooms:
			result.append([room.room, room.room_template, room.position, room.transformation])
			for door in room.doors:
				result.append([door.to_room, door.door_line.from, door.door_line.to, door.type, door.socket])
	return result
