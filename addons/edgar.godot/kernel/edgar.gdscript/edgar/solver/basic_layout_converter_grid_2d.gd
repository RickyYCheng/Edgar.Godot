class_name BasicLayoutConverterGrid2D
extends RefCounted

var _data: LevelGeometryData
var _rng: RandomNumberGenerator
var error := ""

func _init(data: LevelGeometryData, rng: RandomNumberGenerator) -> void:
	_data = data
	_rng = rng

func convert(layout: Dictionary, add_doors: bool = true) -> LayoutGrid2D:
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
		for edge in _data.graph.edges:
			if layout.has(edge.from) and layout.has(edge.to):
				if not _add_pair(layout[edge.from], layout[edge.to], rooms[edge.from], rooms[edge.to]):
					error = "Cannot reconstruct a legal door pair."
					return null
	return result

func _add_pair(a: ConfigurationGrid2D, b: ConfigurationGrid2D, first: LayoutRoomGrid2D, second: LayoutRoomGrid2D) -> bool:
	var space := _data.spaces.get_configuration_space(b, a)
	if not space or not space.contains(b.position - a.position):
		return false
	var count := 0
	var chosen: ConfigurationSpaceSourceGrid2D
	var point: Vector2i
	# Weighted reservoir sampling is uniform over individual matching starts.
	for source in space.reverse_doors:
		var starts := source.get_door_starts(b.position - a.position)
		if starts:
			count += starts.length + 1
			var index := _rng.randi_range(0, count - 1)
			if index <= starts.length:
				chosen = source
				point = starts.get_nth_point(index) + a.position
	if not chosen:
		return false
	var left := chosen.door_line
	var right := chosen.other_door_line
	var span := OrthogonalLineGrid2D.new(point, point + left.line.get_direction_vector() * left.length, left.line.get_direction())
	first.doors.append(LayoutDoorGrid2D.new(a.room, b.room, span.translated(-first.position), left.door_socket, left.type))
	second.doors.append(LayoutDoorGrid2D.new(b.room, a.room, span.switch_orientation().translated(-second.position), right.door_socket, right.type))
	return true
