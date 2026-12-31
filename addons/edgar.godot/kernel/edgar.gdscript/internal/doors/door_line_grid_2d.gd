extends RefCounted

const _DoorLineGrid2D := preload("door_line_grid_2d.gd")
const _DoorSocket := preload("door_socket.gd")
const _DoorType := preload("door_type.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

## The line describes possible starting points, not the door span itself.
var line: _OrthogonalLineGrid2D
var length: int
var door_socket: _DoorSocket
var type: int

func _init(starts: _OrthogonalLineGrid2D, door_length: int, socket: _DoorSocket = null, door_type: int = _DoorType.UNDIRECTED) -> void:
	line = starts
	length = door_length
	door_socket = socket
	type = door_type

func equals(other: _DoorLineGrid2D) -> bool:
	return other != null and line.equals(other.line) and line.get_direction() == other.line.get_direction() \
		and length == other.length and door_socket == other.door_socket and type == other.type

func translated(offset: Vector2i) -> _DoorLineGrid2D:
	return _DoorLineGrid2D.new(line.translated(offset), length, door_socket, type)
