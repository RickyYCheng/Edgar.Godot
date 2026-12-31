extends RefCounted

const _RoomTemplateGrid2D := preload("room_template_grid_2d.gd")
const _TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

var room: Variant
var room_template: _RoomTemplateGrid2D
var position: Variant
var transformation: int

func _init(id: Variant = null, template: _RoomTemplateGrid2D = null, point: Variant = null,
		operation: int = _TransformationGrid2D.IDENTITY) -> void:
	room = id
	room_template = template
	position = point
	transformation = operation
