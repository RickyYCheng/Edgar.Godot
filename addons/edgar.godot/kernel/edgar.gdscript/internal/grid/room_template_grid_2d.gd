extends RefCounted

const _DoorModeGrid2D := preload("../doors/door_mode_grid_2d.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const _RoomTemplateRepeatMode := preload("room_template_repeat_mode.gd")
const _TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

var outline: _PolygonGrid2D
var doors: _DoorModeGrid2D
var name: String
var repeat_mode: int
var allowed_transformations: Array[int]

func _init(shape: _PolygonGrid2D, door_mode: _DoorModeGrid2D, template_name: String = "Room template",
		repeat: int = _RoomTemplateRepeatMode.INHERIT, transformations: Array[int] = [_TransformationGrid2D.IDENTITY]) -> void:
	outline = shape
	doors = door_mode
	name = template_name
	repeat_mode = repeat
	allowed_transformations = transformations.duplicate()
