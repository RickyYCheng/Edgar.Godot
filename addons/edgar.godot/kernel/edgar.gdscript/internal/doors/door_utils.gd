extends RefCounted

const DoorLineGrid2D := preload("door_line_grid_2d.gd")
const OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")
const TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

static func transform_door_line(door: DoorLineGrid2D, operation: int) -> DoorLineGrid2D:
	var line := door.line
	var step := TransformationGrid2D.transform(line.get_direction_vector(), operation)
	var a := TransformationGrid2D.transform(line.from, operation)
	var b := TransformationGrid2D.transform(line.to, operation)
	if operation >= TransformationGrid2D.MIRROR_X:
		a = b + step * door.length
		step = -step
		b = a + step * line.length
	var transformed := OrthogonalLineGrid2D.new(a, b, OrthogonalLineGrid2D.STEPS.find(step))
	return DoorLineGrid2D.new(transformed, door.length, door.door_socket, door.type)

static func merge_door_lines(lines: Array[DoorLineGrid2D]) -> Array[DoorLineGrid2D]:
	var result: Array[DoorLineGrid2D] = []
	for original in lines:
		var door := original
		var step := door.line.get_direction_vector()
		for i in range(result.size() - 1, -1, -1):
			var other := result[i]
			if other.length != door.length or other.type != door.type or other.door_socket != door.door_socket:
				continue
			if other.line.get_direction_vector() != step:
				continue
			var joint: OrthogonalLineGrid2D
			if other.line.to + step == door.line.from:
				joint = OrthogonalLineGrid2D.new(other.line.from, door.line.to)
			elif door.line.to + step == other.line.from:
				joint = OrthogonalLineGrid2D.new(door.line.from, other.line.to)
			else:
				continue
			result.remove_at(i)
			door = DoorLineGrid2D.new(joint, door.length, door.door_socket, door.type)
		result.append(door)
	return result

static func equivalent(first: Array[DoorLineGrid2D], second: Array[DoorLineGrid2D]) -> bool:
	if first.size() != second.size():
		return false
	var remaining := second.duplicate()
	for door in first:
		var index := remaining.find_custom(door.equals)
		if index < 0:
			return false
		remaining.remove_at(index)
	return true
