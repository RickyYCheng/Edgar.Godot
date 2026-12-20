extends Node2D
## A walkable bridge hangs from the door shared by the two scene templates.

const BRIDGE := preload("../shared/ink/footbridge.svg")
var start: Vector2
var end: Vector2


func _init(door: Vector2, left: Vector2, right: Vector2) -> void:
	position = door
	var span := (right - left) * 0.20
	start = door - span
	end = door + span
	rotation = (end - start).angle()
	scale.x = start.distance_to(end) / 160.0


func contains(point: Vector2) -> bool:
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, start, end)) < 16.0


func _draw() -> void:
	draw_texture_rect(BRIDGE, Rect2(-80, -50, 160, 79), false)
