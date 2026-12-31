extends RefCounted

const _DoorSocket := preload("door_socket.gd")

var error := ""

func are_compatible(first: _DoorSocket, second: _DoorSocket) -> bool:
	if first == null:
		return second == null or second.is_compatible_with(null)
	if second == null:
		return first.is_compatible_with(null)
	var forward := first.is_compatible_with(second)
	if forward != second.is_compatible_with(first):
		error = "Door socket compatibility must be symmetric."
		return false
	return forward
