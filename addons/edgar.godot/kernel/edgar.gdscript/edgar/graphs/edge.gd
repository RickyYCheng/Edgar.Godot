class_name EdgarEdge
extends RefCounted

var from: Variant
var to: Variant

func _init(start: Variant, end: Variant) -> void:
	from = start
	to = end
