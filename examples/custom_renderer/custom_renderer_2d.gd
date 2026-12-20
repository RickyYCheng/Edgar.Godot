@tool
extends EdgarRenderer2D
## Preserve the template tiles on the survey layer. On the illustrated layer,
## scatter grass, blossoms and shells along the edges of the original platforms.

func _post_process(layer: TileMapLayer, _source: String) -> void:
	if not layer.get_meta("decorate", false):
		return
	var original := layer.get_used_cells()
	var accents := {}
	for room in layout.rooms:
		if int(room.edgar_layer) != 0:
			continue
		var center := room_center(room)
		for cell in original:
			var relative := Vector2(cell) + Vector2(0.5, 0.5) - center
			var distance := (relative / Vector2(6.2, 4.5)).length()
			if distance > 0.93 or distance < 0.52 or relative.y < 0.5:
				continue
			var kind := layer.get_cell_atlas_coords(cell).x
			var variation := posmod(hash(Vector3i(cell.x, cell.y, seed)), 9)
			if kind > 0 or variation < 2:
				accents[cell] = 5 + variation % 3
	clear(layer)
	for cell in accents:
		layer.set_cell(cell, 0, Vector2i(accents[cell], 0))


func room_center(room: Dictionary) -> Vector2:
	var rect := EdgarRoomTransform2D.bounds(room.outline, room.position)
	return Vector2(rect.get_center() + cell_offset())


## The Tiled limit template traces its inner ring first.
func get_room_cells(room: Dictionary) -> Array[Vector2i]:
	var outline := PackedVector2Array(room.outline)
	if int(room.edgar_layer) == 1:
		outline = outline.slice(0, (outline.size() - 1) >> 1)
	var polygon := Transform2D(0, Vector2(room.position) + Vector2(cell_offset())) * outline
	var rect := EdgarRoomTransform2D.bounds(polygon)
	var cells: Array[Vector2i] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), polygon):
				cells.append(Vector2i(x, y))
	return cells
