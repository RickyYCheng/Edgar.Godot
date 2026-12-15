class_name ConfigurationSpacesGenerator
extends RefCounted

const FORWARD := ConfigurationSpaceDirection.FROM_FIXED_TO_MOVING
var error := ""
var socket_resolver := DefaultDoorSocketResolver.new()

func get_nodes_to_corridor_mapping(level: LevelDescriptionGrid2D) -> Dictionary[Array, RoomDescriptionGrid2D]:
	var graph := level.get_graph()
	error = level.error
	var mapping: Dictionary[Array, RoomDescriptionGrid2D] = {}
	if not graph:
		return mapping
	for room: Variant in graph.vertices:
		var description := level.get_room_description(room)
		if description.is_corridor:
			var ends := graph.get_neighbors(room)
			if mapping.has(ends):
				error = "Parallel corridors cannot be collapsed."
				return {}
			mapping[ends] = description
			mapping[[ends[1], ends[0]]] = description
	return mapping

func get_room_template_instances(template: RoomTemplateGrid2D) -> Array[RoomTemplateInstanceGrid2D]:
	error = ""
	var result: Array[RoomTemplateInstanceGrid2D] = []
	if not template or not template.outline or not template.outline.error.is_empty() or not template.doors:
		error = "Missing or invalid room outline or door mode."
		return []
	if template.allowed_transformations.is_empty() or template.repeat_mode < -1 or template.repeat_mode > RoomTemplateRepeatMode.NO_REPEAT:
		error = "Invalid repeat mode or no allowed transformations."
		return []
	var doors := template.doors.get_doors(template.outline)
	if not template.doors.error.is_empty():
		error = template.doors.error
		return []
	for entry in doors:
		if not entry or not entry.line or not entry.line.is_valid or not entry.line.get_direction() or entry.length < 0:
			error = "Invalid or undirected door line."
			return []
	for operation in template.allowed_transformations:
		var shape := template.outline.transform(operation)
		if not shape:
			error = "Invalid transformation."
			return []
		var offset := -shape.bounding_rectangle.a
		shape = shape.translated(offset).normalized()
		var lines: Array[DoorLineGrid2D] = []
		for door in doors:
			lines.append(DoorUtils.transform_door_line(door, operation).translated(offset))
		var found := false
		for instance in result:
			if instance.room_shape.equals(shape) and DoorUtils.equivalent(instance.door_lines, lines):
				instance.transformations.append(operation)
				found = true
				break
		if not found:
			result.append(RoomTemplateInstanceGrid2D.new(template, shape, lines, [operation]))
	return result

func get_configuration_space(moving: PolygonGrid2D, moving_doors: DoorModeGrid2D,
		fixed: PolygonGrid2D, fixed_doors: DoorModeGrid2D, direction: int = FORWARD,
		offsets: Array[int] = [0]) -> ConfigurationSpaceGrid2D:
	var first := _raw_instance(moving, moving_doors)
	if not first:
		return null
	var second := _raw_instance(fixed, fixed_doors)
	return get_space(first, second, direction, offsets) if second else null

func _raw_instance(shape: PolygonGrid2D, mode: DoorModeGrid2D) -> RoomTemplateInstanceGrid2D:
	if not shape or not shape.error.is_empty() or not mode:
		error = "Missing or invalid polygon or door mode."
		return null
	var lines := mode.get_doors(shape)
	error = mode.error
	return RoomTemplateInstanceGrid2D.new(null, shape, lines, [0]) if error.is_empty() else null

func get_space(moving: RoomTemplateInstanceGrid2D, fixed: RoomTemplateInstanceGrid2D,
		direction: int = FORWARD, offsets: Array[int] = [0]) -> ConfigurationSpaceGrid2D:
	error = ""
	socket_resolver.error = ""
	if offsets.is_empty() or direction not in [FORWARD, ConfigurationSpaceDirection.FROM_MOVING_TO_FIXED]:
		error = "Invalid configuration space direction or offsets."
		return null
	var lines: Array[OrthogonalLineGrid2D] = []
	var sources: Array[ConfigurationSpaceSourceGrid2D] = []
	var fixed_lines := DoorUtils.merge_door_lines(fixed.door_lines)
	var forward := direction == FORWARD
	for a in DoorUtils.merge_door_lines(moving.door_lines):
		if a.type == (DoorType.EXIT if forward else DoorType.ENTRANCE):
			continue
		var step := -a.line.get_direction_vector()
		for b in fixed_lines:
			if b.type == (DoorType.ENTRANCE if forward else DoorType.EXIT):
				continue
			if b.length != a.length or b.line.get_direction_vector() != step:
				continue
			if not socket_resolver.are_compatible(a.door_socket, b.door_socket):
				if not socket_resolver.error.is_empty():
					error = socket_resolver.error
					return null
				continue
			# Opposite door runs slide past each other. Their start indices add.
			for offset in offsets:
				var start := b.line.from - a.line.from + b.length * step + Vector2i(-step.y, step.x) * offset
				var end := start + (a.line.length + b.line.length) * step
				var line := OrthogonalLineGrid2D.new(start, end, b.line.get_direction())
				lines.append(line)
				sources.append(ConfigurationSpaceSourceGrid2D.new(line, b, a))
	var legal := PolygonOverlap.remove_overlapping(moving.room_shape, fixed.room_shape, lines)
	return ConfigurationSpaceGrid2D.new(OrthogonalLineIntersection.remove_intersections(legal), sources)

func get_configuration_space_over_corridor(moving: PolygonGrid2D, moving_doors: DoorModeGrid2D,
		fixed: PolygonGrid2D, fixed_doors: DoorModeGrid2D, corridor: PolygonGrid2D, corridor_doors: DoorModeGrid2D,
		direction: int = FORWARD) -> ConfigurationSpaceGrid2D:
	var first := _raw_instance(moving, moving_doors)
	if not first:
		return null
	var second := _raw_instance(fixed, fixed_doors)
	if not second:
		return null
	var middle := _raw_instance(corridor, corridor_doors)
	return get_configuration_space_over_corridors(first, second, [middle], direction) if middle else null

func get_configuration_space_over_corridors(moving: RoomTemplateInstanceGrid2D, fixed: RoomTemplateInstanceGrid2D,
		corridors: Array[RoomTemplateInstanceGrid2D], direction: int = FORWARD) -> ConfigurationSpaceGrid2D:
	var result: Array[OrthogonalLineGrid2D] = []
	for corridor in corridors:
		var positions := get_space(corridor, fixed, direction)
		if not positions:
			return null
		# Sweep each corridor door over its feasible translations. Actual corridor
		# placement checks both neighbors and every other room in stage two.
		var swept: Array[DoorLineGrid2D] = []
		for door in DoorUtils.merge_door_lines(corridor.door_lines):
			var step := door.line.get_direction_vector()
			for position in positions.lines:
				var travel := position.to - position.from
				if travel.x * step.y == travel.y * step.x:
					var start := position.from if travel.sign() == step else position.to
					var a := door.line.from + start
					var b := a + step * (door.line.length + position.length)
					var line := OrthogonalLineGrid2D.new(a, b, door.line.get_direction())
					swept.append(DoorLineGrid2D.new(line, door.length, door.door_socket, door.type))
				else:
					for point in position.get_points():
						swept.append(door.translated(point))
		var proxy := RoomTemplateInstanceGrid2D.new(null, fixed.room_shape, swept, [])
		var space := get_space(moving, proxy, direction)
		if not space:
			return null
		result.append_array(space.lines)
	return ConfigurationSpaceGrid2D.new(OrthogonalLineIntersection.remove_intersections(result))
