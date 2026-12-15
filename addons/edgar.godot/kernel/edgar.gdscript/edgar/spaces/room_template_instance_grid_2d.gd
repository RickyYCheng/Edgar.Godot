class_name RoomTemplateInstanceGrid2D
extends RefCounted

var room_template: RoomTemplateGrid2D
var room_shape: PolygonGrid2D
var door_lines: Array[DoorLineGrid2D]
var transformations: Array[int]

func _init(template: RoomTemplateGrid2D, shape: PolygonGrid2D, lines: Array[DoorLineGrid2D], operations: Array[int]) -> void:
	room_template = template
	room_shape = shape
	door_lines = lines
	transformations = operations
