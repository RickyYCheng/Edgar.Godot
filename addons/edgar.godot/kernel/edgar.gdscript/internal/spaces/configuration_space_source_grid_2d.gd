extends RefCounted

const _DoorLineGrid2D := preload("../doors/door_line_grid_2d.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

var configuration_space_line: _OrthogonalLineGrid2D
var door_line: _DoorLineGrid2D
var other_door_line: _DoorLineGrid2D

func _init(line: _OrthogonalLineGrid2D, fixed: _DoorLineGrid2D, moving: _DoorLineGrid2D) -> void:
	configuration_space_line = line
	door_line = fixed
	other_door_line = moving

func get_door_starts(position: Vector2i) -> _OrthogonalLineGrid2D:
	var index := configuration_space_line.contains(position)
	if index < 0:
		return null
	var low := maxi(0, index - other_door_line.line.length)
	var high := mini(door_line.line.length, index)
	return door_line.line.shrink(low, door_line.line.length - high)
