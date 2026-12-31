extends RefCounted

const RoomTemplateGrid2D := preload("room_template_grid_2d.gd")
const TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

var room: Variant
var room_template: RoomTemplateGrid2D
var position: Variant
var transformation: int

func _init(id: Variant = null, template: RoomTemplateGrid2D = null, point: Variant = null,
		operation: int = TransformationGrid2D.IDENTITY) -> void:
	room = id
	room_template = template
	position = point
	transformation = operation
