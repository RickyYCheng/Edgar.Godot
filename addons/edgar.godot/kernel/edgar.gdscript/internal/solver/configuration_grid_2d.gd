extends RefCounted

const _RoomTemplateInstanceGrid2D := preload("../spaces/room_template_instance_grid_2d.gd")

var room: Variant
var room_shape: _RoomTemplateInstanceGrid2D
var position: Vector2i
var center: Vector2i:
	get: return position + room_shape.room_shape.bounding_rectangle.center

func _init(id: Variant, shape: _RoomTemplateInstanceGrid2D, offset: Vector2i = Vector2i.ZERO) -> void:
	room = id
	room_shape = shape
	position = offset
