class_name LayoutDoorGrid2D
extends RefCounted

var from_room: Variant
var to_room: Variant
var door_line: OrthogonalLineGrid2D
var socket: DoorSocket
var type: int

func _init(source: Variant, target: Variant, line: OrthogonalLineGrid2D, door_socket: DoorSocket = null, door_type: int = DoorType.UNDIRECTED) -> void:
	from_room = source
	to_room = target
	door_line = line
	socket = door_socket
	type = door_type
