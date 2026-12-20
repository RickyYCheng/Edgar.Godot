@tool
extends EdgarRenderer2D
## Preserve the template tiles on the survey layer. On the illustrated layer,
## scatter grass, blossoms and shells along the edges of the original platforms.

func _post_process(layer: TileMapLayer, _source: String) -> void:
	if not layer.get_meta("decorate", false):
		_style_shore(layer)
		return
	decorate_layer(layer, layout.rooms)


func decorate_layer(layer: TileMapLayer, rooms: Array) -> void:
	var original := layer.get_used_cells()
	var accents := {}
	for room in rooms:
		if int(room.edgar_layer) != 0:
			continue
		var center := room_center(room)
		# A scene template can have no ledge on the visible shore.
		# Always grow one patch on each side of the landing.
		accents[Vector2i(center) + Vector2i(-4, 1)] = 5
		accents[Vector2i(center) + Vector2i(3, 1)] = 6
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


func _style_shore(layer: TileMapLayer) -> void:
	if not layer.tile_set or layer.tile_set.resource_name != "new_tile_set":
		return
	var walls := layer.get_used_cells_by_id(0, Vector2i.ZERO)
	var solid := {}
	for cell in walls:
		solid[cell] = true
	for cell in walls:
		var top := not solid.has(cell + Vector2i.UP)
		var bottom := not solid.has(cell + Vector2i.DOWN)
		var variation := posmod(hash(Vector3i(cell.x, cell.y, seed)), 16)
		var tile := 0 if variation < 3 else 1 if variation < 6 else 5 if variation == 6 else 6
		if top:
			tile = 4 if bottom else 2
		elif bottom:
			tile = 3
		layer.set_cell(cell, 0, Vector2i(tile, 1))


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
