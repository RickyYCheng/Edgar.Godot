extends RefCounted

const RoomTemplateGrid2D := preload("room_template_grid_2d.gd")

var is_corridor: bool
var room_templates: Array[RoomTemplateGrid2D]

func _init(corridor: bool, templates: Array[RoomTemplateGrid2D]) -> void:
	is_corridor = corridor
	room_templates = templates.duplicate()
