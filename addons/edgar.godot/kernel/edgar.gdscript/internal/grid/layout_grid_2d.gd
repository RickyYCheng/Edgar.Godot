extends RefCounted

const _LayoutRoomGrid2D := preload("layout_room_grid_2d.gd")

var rooms: Array[_LayoutRoomGrid2D]

func _init(layout_rooms: Array[_LayoutRoomGrid2D] = []) -> void:
	rooms = layout_rooms

func get_room(id: Variant) -> _LayoutRoomGrid2D:
	for room in rooms:
		if is_same(room.room, id):
			return room
	return null
