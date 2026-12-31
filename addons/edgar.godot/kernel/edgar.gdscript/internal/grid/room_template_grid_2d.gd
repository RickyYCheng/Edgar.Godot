extends RefCounted

const DoorModeGrid2D := preload("../doors/door_mode_grid_2d.gd")
const PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const RoomTemplateRepeatMode := preload("room_template_repeat_mode.gd")
const TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

var outline: PolygonGrid2D
var doors: DoorModeGrid2D
var name: String
var repeat_mode: int
var allowed_transformations: Array[int]

func _init(shape: PolygonGrid2D, door_mode: DoorModeGrid2D, template_name: String = "Room template",
		repeat: int = RoomTemplateRepeatMode.INHERIT, transformations: Array[int] = [TransformationGrid2D.IDENTITY]) -> void:
	outline = shape
	doors = door_mode
	name = template_name
	repeat_mode = repeat
	allowed_transformations = transformations.duplicate()
