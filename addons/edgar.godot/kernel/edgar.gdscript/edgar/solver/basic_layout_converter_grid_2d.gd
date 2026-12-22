class_name BasicLayoutConverterGrid2D
extends RefCounted

const _Doors := preload("door_choices.gd")

var _data: LevelGeometryData
var _rng: RandomNumberGenerator
var error := ""

func _init(data: LevelGeometryData, rng: RandomNumberGenerator) -> void:
	_data = data
	_rng = rng

func convert(layout: Dictionary, add_doors: bool = true) -> LayoutGrid2D:
	error = ""
	var result := LayoutGrid2D.new()
	var rooms: Dictionary[Variant, LayoutRoomGrid2D] = {}
	for id: Variant in _data.graph.vertices:
		if not layout.has(id):
			continue
		var config: ConfigurationGrid2D = layout[id]
		var shape := config.room_shape
		var operation: int
		if _data.operations.has(id):
			operation = _data.operations[id]
		else:
			operation = shape.transformations[_rng.randi_range(0, shape.transformations.size() - 1)]
		var outline := shape.room_template.outline.transform(operation)
		var position := config.position - outline.bounding_rectangle.a
		var description := _data.level.get_room_description(id)
		var room := LayoutRoomGrid2D.new(id, outline, position, description.is_corridor, shape.room_template, description, operation)
		rooms[id] = room
		result.rooms.append(room)
	if add_doors:
		var used: Dictionary[Variant, _Doors.Choice] = {}
		for edge in _data.graph.edges:
			if not layout.has(edge.from) or not layout.has(edge.to):
				continue
			var reverse := rooms[edge.to].is_corridor
			var a: Variant = edge.to if reverse else edge.from
			var b: Variant = edge.from if reverse else edge.to
			var choices := _Doors.available(_data.spaces, layout[a], layout[b], reverse)
			if rooms[a].is_corridor:
				var ends := _data.graph.get_neighbors(a)
				var other: Variant = ends[1] if is_same(ends[0], b) else ends[0]
				if used.has(a):
					choices = _Doors.with_exit(choices, [used[a]])
				elif layout.has(other):
					choices = _Doors.with_exit(choices, _Doors.available(_data.spaces, layout[a], layout[other]))
			var selected := _Doors.choose(choices, _rng, reverse)
			if not selected:
				error = "Cannot reconstruct a legal door pair."
				return null
			if rooms[a].is_corridor:
				used[a] = selected
			_add_pair(layout[a], selected, rooms[a], rooms[b])
	return result

static func _add_pair(a: ConfigurationGrid2D, choice: _Doors.Choice,
		first: LayoutRoomGrid2D, second: LayoutRoomGrid2D) -> void:
	var left := choice.entry
	var right := choice.exit
	var point := left.line.get_nth_point(choice.low) + a.position
	var span := OrthogonalLineGrid2D.new(point, point + left.line.get_direction_vector() * left.length, left.line.get_direction())
	first.doors.append(LayoutDoorGrid2D.new(first.room, second.room, span.translated(-first.position), left.door_socket, left.type))
	second.doors.append(LayoutDoorGrid2D.new(second.room, first.room, span.switch_orientation().translated(-second.position), right.door_socket, right.type))
