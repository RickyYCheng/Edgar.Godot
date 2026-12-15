class_name LayoutRoomGrid2D
extends RefCounted

var room: Variant
var room_description: RoomDescriptionGrid2D
var outline: PolygonGrid2D
var position: Vector2i
var room_template: RoomTemplateGrid2D
var is_corridor: bool
var doors: Array[LayoutDoorGrid2D] = []
var transformation: int

func _init(id: Variant, polygon: PolygonGrid2D, offset: Vector2i, corridor: bool,
		template: RoomTemplateGrid2D, description: RoomDescriptionGrid2D, operation: int) -> void:
	room = id
	outline = polygon
	position = offset
	is_corridor = corridor
	room_template = template
	room_description = description
	transformation = operation
