class_name RoomTemplateGrid2D
extends RefCounted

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
