extends RefCounted

const _DoorSocket := preload("door_socket.gd")
const _DoorType := preload("door_type.gd")

var from: Vector2i
var to: Vector2i
var socket: _DoorSocket
var type: int

func _init(start: Vector2i, end: Vector2i, door_socket: _DoorSocket = null, door_type: int = _DoorType.UNDIRECTED) -> void:
	from = start
	to = end
	socket = door_socket
	type = door_type
