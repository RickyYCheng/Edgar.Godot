class_name EdgarChain
extends RefCounted

var nodes: Array
var number: int
var is_from_face: bool

func _init(rooms: Array, index: int, face: bool = false) -> void:
	nodes = rooms.duplicate()
	number = index
	is_from_face = face
