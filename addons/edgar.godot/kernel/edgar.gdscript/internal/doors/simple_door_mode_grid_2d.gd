extends "door_mode_grid_2d.gd"

const _DoorSocket := preload("door_socket.gd")

var door_length: int
var corner_distance: int
var door_socket: _DoorSocket

func _init(length: int, distance: int, socket: _DoorSocket = null) -> void:
	door_length = length
	corner_distance = distance
	door_socket = socket

func get_doors(room_shape: _PolygonGrid2D) -> Array[_DoorLineGrid2D]:
	error = ""
	if door_length < 0 or corner_distance < 0:
		error = "Door length and corner distance must be nonnegative."
		return []
	var result: Array[_DoorLineGrid2D] = []
	for side in room_shape.get_lines():
		if side.length >= 2 * corner_distance + door_length:
			result.append(_DoorLineGrid2D.new(side.shrink(corner_distance, corner_distance + door_length), door_length, door_socket))
	return result
