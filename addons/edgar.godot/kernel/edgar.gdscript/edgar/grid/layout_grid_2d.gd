class_name LayoutGrid2D
extends RefCounted

var rooms: Array[LayoutRoomGrid2D]

func _init(layout_rooms: Array[LayoutRoomGrid2D] = []) -> void:
	rooms = layout_rooms

func get_room(id: Variant) -> LayoutRoomGrid2D:
	for room in rooms:
		if is_same(room.room, id):
			return room
	return null
