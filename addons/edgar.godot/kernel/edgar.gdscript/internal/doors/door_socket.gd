@abstract
extends RefCounted

const DoorSocket := preload("door_socket.gd")

@abstract func is_compatible_with(other: DoorSocket) -> bool
