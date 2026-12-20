extends Node2D
## Draw normalized outlines and local door lines in the same projection as the tiles.
## The anchor offset is already measured in cells.

const PROJECTION := preload("voyage.gd").PROJECTION
const INK := Color("24283f")

var renderer: EdgarRenderer2D


func _draw() -> void:
	if not renderer:
		return
	var offset := Vector2(renderer.cell_offset())
	var openings := {}
	for room in renderer.layout.rooms:
		if int(room.edgar_layer) != 0:
			continue
		var at := Vector2(room.position) + offset
		var points := PROJECTION * (Transform2D(0, at) * PackedVector2Array(room.outline))
		draw_colored_polygon(points, Color("22203c28"))
		var top := points[0]
		for corner in points:
			if corner.y < top.y:
				top = corner
		points.append(points[0])
		draw_polyline(points, INK, 5, true)
		draw_polyline(points, Color("ffefae"), 2, true)
		for door in room.doors:
			var a := PROJECTION * (Vector2(door.door_line.from) + at)
			var b := PROJECTION * (Vector2(door.door_line.to) + at)
			openings[a.lerp(b, 0.5)] = [a, b]
		_label(top + Vector2(16, -10), room.room, room.is_pivot)
	for span in openings.values():
		draw_line(span[0], span[1], INK, 12, true)
		draw_line(span[0], span[1], Color("65ffb2"), 6, true)
		for p in span:
			draw_circle(p, 7, INK, true, -1, true)
			draw_circle(p, 4.5, Color("fff0a7"), true, -1, true)


func _label(at: Vector2, title: String, pivot: bool) -> void:
	var label := title.to_upper() + ("   ★" if pivot else "")
	var font := ThemeDB.fallback_font
	var extent := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	var box := Rect2(at - Vector2(8, 21), extent + Vector2(18, 6))
	draw_rect(box, INK)
	draw_string(font, at - Vector2(0, 2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
			Color("ffda55") if pivot else Color("fff6ce"))
