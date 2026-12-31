extends RefCounted

const _DoorLineGrid2D := preload("../doors/door_line_grid_2d.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const _RoomTemplateGrid2D := preload("../grid/room_template_grid_2d.gd")

var room_template: _RoomTemplateGrid2D
var room_shape: _PolygonGrid2D
var door_lines: Array[_DoorLineGrid2D]
var transformations: Array[int]

func _init(template: _RoomTemplateGrid2D, shape: _PolygonGrid2D, lines: Array[_DoorLineGrid2D], operations: Array[int]) -> void:
	room_template = template
	room_shape = shape
	door_lines = lines
	transformations = operations
