extends RefCounted

const _DoorLineGrid2D := preload("door_line_grid_2d.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")
const _TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

static func transform_door_line(door: _DoorLineGrid2D, operation: int) -> _DoorLineGrid2D:
	var line := door.line
	var step := _TransformationGrid2D.transform(line.get_direction_vector(), operation)
	var a := _TransformationGrid2D.transform(line.from, operation)
	var b := _TransformationGrid2D.transform(line.to, operation)
	if operation >= _TransformationGrid2D.MIRROR_X:
		a = b + step * door.length
		step = -step
		b = a + step * line.length
	var transformed := _OrthogonalLineGrid2D.new(a, b, _OrthogonalLineGrid2D.STEPS.find(step))
	return _DoorLineGrid2D.new(transformed, door.length, door.door_socket, door.type)

static func merge_door_lines(lines: Array[_DoorLineGrid2D]) -> Array[_DoorLineGrid2D]:
	var result: Array[_DoorLineGrid2D] = []
	for original in lines:
		var door := original
		var step := door.line.get_direction_vector()
		for i in range(result.size() - 1, -1, -1):
			var other := result[i]
			if other.length != door.length or other.type != door.type or other.door_socket != door.door_socket:
				continue
			if other.line.get_direction_vector() != step:
				continue
			var joint: _OrthogonalLineGrid2D
			if other.line.to + step == door.line.from:
				joint = _OrthogonalLineGrid2D.new(other.line.from, door.line.to)
			elif door.line.to + step == other.line.from:
				joint = _OrthogonalLineGrid2D.new(door.line.from, other.line.to)
			else:
				continue
			result.remove_at(i)
			door = _DoorLineGrid2D.new(joint, door.length, door.door_socket, door.type)
		result.append(door)
	return result

static func equivalent(first: Array[_DoorLineGrid2D], second: Array[_DoorLineGrid2D]) -> bool:
	if first.size() != second.size():
		return false
	var remaining := second.duplicate()
	for door in first:
		var index := remaining.find_custom(door.equals)
		if index < 0:
			return false
		remaining.remove_at(index)
	return true
