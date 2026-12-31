extends RefCounted

const _ConfigurationSpaceDirection := preload("configuration_space_direction.gd")
const _ConfigurationSpaceGrid2D := preload("configuration_space_grid_2d.gd")
const _ConfigurationSpaceSourceGrid2D := preload("configuration_space_source_grid_2d.gd")
const _DefaultDoorSocketResolver := preload("../doors/default_door_socket_resolver.gd")
const _DoorLineGrid2D := preload("../doors/door_line_grid_2d.gd")
const _DoorModeGrid2D := preload("../doors/door_mode_grid_2d.gd")
const _DoorType := preload("../doors/door_type.gd")
const _DoorUtils := preload("../doors/door_utils.gd")
const _LevelDescriptionGrid2D := preload("../grid/level_description_grid_2d.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")
const _OrthogonalLineIntersection := preload("../geometry/orthogonal_line_intersection.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const _PolygonOverlap := preload("../geometry/polygon_overlap.gd")
const _RoomDescriptionGrid2D := preload("../grid/room_description_grid_2d.gd")
const _RoomTemplateGrid2D := preload("../grid/room_template_grid_2d.gd")
const _RoomTemplateInstanceGrid2D := preload("room_template_instance_grid_2d.gd")
const _RoomTemplateRepeatMode := preload("../grid/room_template_repeat_mode.gd")

const FORWARD := _ConfigurationSpaceDirection.FROM_FIXED_TO_MOVING
var error := ""
var socket_resolver := _DefaultDoorSocketResolver.new()

func get_nodes_to_corridor_mapping(level: _LevelDescriptionGrid2D) -> Dictionary[Array, _RoomDescriptionGrid2D]:
	var graph := level.get_graph()
	error = level.error
	var mapping: Dictionary[Array, _RoomDescriptionGrid2D] = {}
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

func get_room_template_instances(template: _RoomTemplateGrid2D) -> Array[_RoomTemplateInstanceGrid2D]:
	error = ""
	var result: Array[_RoomTemplateInstanceGrid2D] = []
	if not template or not template.outline or not template.outline.error.is_empty() or not template.doors:
		error = "Missing or invalid room outline or door mode."
		return []
	if template.allowed_transformations.is_empty() or template.repeat_mode < -1 or template.repeat_mode > _RoomTemplateRepeatMode.NO_REPEAT:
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
		var lines: Array[_DoorLineGrid2D] = []
		for door in doors:
			lines.append(_DoorUtils.transform_door_line(door, operation).translated(offset))
		var found := false
		for instance in result:
			if instance.room_shape.equals(shape) and _DoorUtils.equivalent(instance.door_lines, lines):
				instance.transformations.append(operation)
				found = true
				break
		if not found:
			result.append(_RoomTemplateInstanceGrid2D.new(template, shape, lines, [operation]))
	return result

func get_configuration_space(moving: _PolygonGrid2D, moving_doors: _DoorModeGrid2D,
		fixed: _PolygonGrid2D, fixed_doors: _DoorModeGrid2D, direction: int = FORWARD,
		offsets: Array[int] = [0]) -> _ConfigurationSpaceGrid2D:
	var first := _raw_instance(moving, moving_doors)
	if not first:
		return null
	var second := _raw_instance(fixed, fixed_doors)
	return get_space(first, second, direction, offsets) if second else null

func _raw_instance(shape: _PolygonGrid2D, mode: _DoorModeGrid2D) -> _RoomTemplateInstanceGrid2D:
	if not shape or not shape.error.is_empty() or not mode:
		error = "Missing or invalid polygon or door mode."
		return null
	var lines := mode.get_doors(shape)
	error = mode.error
	return _RoomTemplateInstanceGrid2D.new(null, shape, lines, [0]) if error.is_empty() else null

func get_space(moving: _RoomTemplateInstanceGrid2D, fixed: _RoomTemplateInstanceGrid2D,
		direction: int = FORWARD, offsets: Array[int] = [0]) -> _ConfigurationSpaceGrid2D:
	var sources := _sources(moving, fixed, direction, offsets)
	if not error.is_empty():
		return null
	var lines: Array[_OrthogonalLineGrid2D] = []
	for source in sources:
		lines.append(source.configuration_space_line)
	var legal := _PolygonOverlap.remove_overlapping(moving.room_shape, fixed.room_shape, lines)
	return _ConfigurationSpaceGrid2D.new(_OrthogonalLineIntersection.remove_intersections(legal), sources)

func _sources(moving: _RoomTemplateInstanceGrid2D, fixed: _RoomTemplateInstanceGrid2D,
		direction: int, offsets: Array[int]) -> Array[_ConfigurationSpaceSourceGrid2D]:
	error = ""
	socket_resolver.error = ""
	if offsets.is_empty() or direction not in [FORWARD, _ConfigurationSpaceDirection.FROM_MOVING_TO_FIXED]:
		error = "Invalid configuration space direction or offsets."
		return []
	var sources: Array[_ConfigurationSpaceSourceGrid2D] = []
	var fixed_lines := _DoorUtils.merge_door_lines(fixed.door_lines)
	var forward := direction == FORWARD
	for a in _DoorUtils.merge_door_lines(moving.door_lines):
		if a.type == (_DoorType.EXIT if forward else _DoorType.ENTRANCE):
			continue
		var step := -a.line.get_direction_vector()
		for b in fixed_lines:
			if b.type == (_DoorType.ENTRANCE if forward else _DoorType.EXIT):
				continue
			if b.length != a.length or b.line.get_direction_vector() != step:
				continue
			if not socket_resolver.are_compatible(a.door_socket, b.door_socket):
				if not socket_resolver.error.is_empty():
					error = socket_resolver.error
					return []
				continue
			# Opposite door runs slide past each other. Their start indices add.
			for offset in offsets:
				var start := b.line.from - a.line.from + b.length * step + Vector2i(-step.y, step.x) * offset
				var end := start + (a.line.length + b.line.length) * step
				var line := _OrthogonalLineGrid2D.new(start, end, b.line.get_direction())
				sources.append(_ConfigurationSpaceSourceGrid2D.new(line, b, a))
	return sources

func get_configuration_space_over_corridor(moving: _PolygonGrid2D, moving_doors: _DoorModeGrid2D,
		fixed: _PolygonGrid2D, fixed_doors: _DoorModeGrid2D, corridor: _PolygonGrid2D, corridor_doors: _DoorModeGrid2D,
		direction: int = FORWARD) -> _ConfigurationSpaceGrid2D:
	var first := _raw_instance(moving, moving_doors)
	if not first:
		return null
	var second := _raw_instance(fixed, fixed_doors)
	if not second:
		return null
	var middle := _raw_instance(corridor, corridor_doors)
	return get_configuration_space_over_corridors(first, second, [middle], direction) if middle else null

func get_configuration_space_over_corridors(moving: _RoomTemplateInstanceGrid2D, fixed: _RoomTemplateInstanceGrid2D,
		corridors: Array[_RoomTemplateInstanceGrid2D], direction: int = FORWARD) -> _ConfigurationSpaceGrid2D:
	error = ""
	var result: Array[_OrthogonalLineGrid2D] = []
	for corridor in corridors:
		var entries := _placements(corridor, fixed, direction)
		if not error.is_empty():
			return null
		var exits := _placements(moving, corridor, direction)
		if not error.is_empty():
			return null
		# Keep distinct door runs even where their placement intervals overlap.
		for outgoing in exits:
			for incoming in entries:
				if _same_port(incoming.other_door_line, outgoing.door_line):
					continue
				_sum_translations(result, incoming.configuration_space_line, outgoing.configuration_space_line)
	var legal := _PolygonOverlap.remove_overlapping(moving.room_shape, fixed.room_shape, result)
	return _ConfigurationSpaceGrid2D.new(_OrthogonalLineIntersection.remove_intersections(legal))

func _placements(moving: _RoomTemplateInstanceGrid2D, fixed: _RoomTemplateInstanceGrid2D,
		direction: int) -> Array[_ConfigurationSpaceSourceGrid2D]:
	var result: Array[_ConfigurationSpaceSourceGrid2D] = []
	for source in _sources(moving, fixed, direction, [0]):
		var parts := _PolygonOverlap.remove_overlapping(moving.room_shape, fixed.room_shape, [source.configuration_space_line])
		for part in parts:
			result.append(_ConfigurationSpaceSourceGrid2D.new(part, source.door_line, source.other_door_line))
	return result

static func _same_port(a: _DoorLineGrid2D, b: _DoorLineGrid2D) -> bool:
	return a.equals(b) or (a.length == 0 and b.length == 0 and a.line.length == 0 and b.line.length == 0
		and a.line.from == b.line.from)

static func _sum_translations(result: Array[_OrthogonalLineGrid2D], incoming: _OrthogonalLineGrid2D,
		outgoing: _OrthogonalLineGrid2D) -> void:
	var x := incoming.get_normalized()
	var y := outgoing.get_normalized()
	if x.length < y.length:
		var swap := x
		x = y
		y = swap
	if y.length == 0 or x.get_direction() == y.get_direction():
		var line := _OrthogonalLineGrid2D.new(x.from + y.from, x.to + y.to, x.get_direction())
		if line.length > 0 and outgoing.get_direction_vector() == -line.get_direction_vector():
			line = line.switch_orientation()
		result.append(line)
	else:
		# Perpendicular ranges span a rectangle. Sweep the shorter side.
		for index in y.length + 1:
			result.append(x.translated(y.get_nth_point(index)))
