class_name FixedConfigurationConstraint
extends RefCounted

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
