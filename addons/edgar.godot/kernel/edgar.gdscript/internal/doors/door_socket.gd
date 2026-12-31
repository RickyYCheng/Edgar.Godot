@abstract
extends RefCounted

const _DoorSocket := preload("door_socket.gd")

@abstract func is_compatible_with(other: _DoorSocket) -> bool
