extends Node2D
## Draw the actual normalized polygons and both endpoints of each door.
## The source TileMapLayer is drawn just below this overlay.

var renderer: EdgarRenderer2D


func _draw() -> void:
	if not renderer:
		return
	var offset := Vector2(renderer.cell_offset())
	for room in renderer.layout.rooms:
		if int(room.edgar_layer) != 0:
			continue
		var at := Vector2(room.position) + offset
		var points := Transform2D(0, at) * PackedVector2Array(room.outline)
		points.append(points[0])
		draw_colored_polygon(points.slice(0, -1), Color("28233e30"))
		draw_polyline(points, Color("fff0a7"), 0.2, true)
		for door in room.doors:
			var a := Vector2(door.door_line.from) + at
			var b := Vector2(door.door_line.to) + at
			draw_line(a, b, Color("28233e"), 0.75, true)
			draw_line(a, b, Color("65ffb2"), 0.42, true)
			draw_circle(a, 0.38, Color("fff0a7"))
			draw_circle(b, 0.38, Color("fff0a7"))
