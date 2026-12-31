extends RefCounted

const _LayoutDoorGrid2D := preload("layout_door_grid_2d.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const _RoomDescriptionGrid2D := preload("room_description_grid_2d.gd")
const _RoomTemplateGrid2D := preload("room_template_grid_2d.gd")

var room: Variant
var room_description: _RoomDescriptionGrid2D
var outline: _PolygonGrid2D
var position: Vector2i
var room_template: _RoomTemplateGrid2D
var is_corridor: bool
var doors: Array[_LayoutDoorGrid2D] = []
var transformation: int

func _init(id: Variant, polygon: _PolygonGrid2D, offset: Vector2i, corridor: bool,
		template: _RoomTemplateGrid2D, description: _RoomDescriptionGrid2D, operation: int) -> void:
	room = id
	outline = polygon
	position = offset
	is_corridor = corridor
	room_template = template
	room_description = description
	transformation = operation
