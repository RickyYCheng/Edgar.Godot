extends RefCounted

const DoorSocket := preload("../doors/door_socket.gd")
const DoorType := preload("../doors/door_type.gd")
const OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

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
