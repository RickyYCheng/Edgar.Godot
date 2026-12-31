extends RefCounted

const _DoorSocket := preload("../doors/door_socket.gd")
const _DoorType := preload("../doors/door_type.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

var from_room: Variant
var to_room: Variant
var door_line: _OrthogonalLineGrid2D
var socket: _DoorSocket
var type: int

func _init(source: Variant, target: Variant, line: _OrthogonalLineGrid2D, door_socket: _DoorSocket = null, door_type: int = _DoorType.UNDIRECTED) -> void:
	from_room = source
	to_room = target
	door_line = line
	socket = door_socket
	type = door_type
