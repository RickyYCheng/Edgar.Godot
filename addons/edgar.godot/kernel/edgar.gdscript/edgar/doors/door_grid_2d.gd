class_name DoorGrid2D
extends RefCounted

var from: Vector2i
var to: Vector2i
var socket: DoorSocket
var type: int

func _init(start: Vector2i, end: Vector2i, door_socket: DoorSocket = null, door_type: int = DoorType.UNDIRECTED) -> void:
	from = start
	to = end
	socket = door_socket
	type = door_type
