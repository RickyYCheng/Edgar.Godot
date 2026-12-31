extends RefCounted

const DoorLineGrid2D := preload("door_line_grid_2d.gd")
const DoorSocket := preload("door_socket.gd")
const DoorType := preload("door_type.gd")
const OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

## The line describes possible starting points, not the door span itself.
var line: OrthogonalLineGrid2D
var length: int
var door_socket: DoorSocket
var type: int

func _init(starts: OrthogonalLineGrid2D, door_length: int, socket: DoorSocket = null, door_type: int = DoorType.UNDIRECTED) -> void:
	line = starts
	length = door_length
	door_socket = socket
	type = door_type

func equals(other: DoorLineGrid2D) -> bool:
	return other != null and line.equals(other.line) and line.get_direction() == other.line.get_direction() \
		and length == other.length and door_socket == other.door_socket and type == other.type

func translated(offset: Vector2i) -> DoorLineGrid2D:
	return DoorLineGrid2D.new(line.translated(offset), length, door_socket, type)
