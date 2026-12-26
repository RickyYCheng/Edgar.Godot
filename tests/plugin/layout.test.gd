# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const VAULT := preload("res://examples/shared/dungeon/vault.edgar-graph")


func test_generated_paths_use_actual_corridors_and_paired_doors() -> void:
	var gen := EdgarGodotGenerator.from_resource(VAULT)
	for seed in 32:
		var layout := gen.generate_layout_with_seed_injection(seed)
		var grid := EdgarLayoutGrid.from_layout(layout, Vector2i(-19, 7))
		expect(grid != null)
		if not grid:
			return
		expect_equal(grid.rooms.size(), 14)
		var from := Vector2i.MAX
		var to := Vector2i.MAX
		var halls := 0
		for cell in grid.cells:
			match grid.room_at(cell):
				"Entry": from = cell
				"Vault": to = cell
		for room in grid.rooms.values():
			if room.is_corridor:
				halls += 1
				expect_equal(room.doors.size(), 2)
		expect_equal(halls, 7)
		var path := grid.path(from, to)
		expect_not(path.is_empty())
		expect(path.any(func(cell): return grid.rooms[grid.room_at(cell)].is_corridor))
		for i in range(1, path.size()):
			expect(grid.can_step(path[i], path[i-1]))
		expect_empty(grid.path(from, to, func(cell): return grid.room_at(cell) == "Hall 1"))


func test_contact_alone_does_not_open_a_wall() -> void:
	var a := {"room": "a", "position": Vector2.ZERO, "doors": [],
		"outline": [Vector2.ZERO, Vector2(3, 0), Vector2(3, 3), Vector2(0, 3)]}
	var b := a.duplicate(true)
	b.room = "b"
	b.position.x = 3
	var layout := {"rooms": [a, b]}
	var grid := EdgarLayoutGrid.from_layout(layout)
	expect_not(grid.can_step(Vector2i(2, 1), Vector2i(3, 1)))
	expect_equal(grid.rooms_within_hops(["a"], 5), {"a": 0})
	a.doors.append({"from_room": "a", "to_room": "b", "door_line": {"from": Vector2(3, 1), "to": Vector2(3, 2)}})
	expect_equal(grid.rooms_within_hops(["a"], 1), {"a": 0})
	expect_equal(EdgarLayoutGrid.from_layout(layout), null)
	b.doors.append({"from_room": "b", "to_room": "a", "door_line": {"from": Vector2(0, 2), "to": Vector2(0, 1)}})
	grid = EdgarLayoutGrid.from_layout(layout)
	expect_equal(grid.rooms_within_hops(["a"], 1), {"a": 0, "b": 1})
	expect_equal(grid.rooms_within_hops(["b"], 1), {"b": 0, "a": 1})
	var block_return := func(door: Dictionary): return door.from_room == "b" and door.to_room == "a"
	expect_equal(grid.rooms_within_hops(["a"], 1, block_return), {"a": 0, "b": 1})
	expect_equal(grid.rooms_within_hops(["b"], 1, block_return), {"b": 0})
	expect(grid.can_step(Vector2i(2, 1), Vector2i(3, 1)))
	expect_not(grid.can_step(Vector2i(2, 0), Vector2i(3, 0)))
	expect_empty(grid.path(Vector2i(-1, 2), Vector2i.ZERO))
	expect_equal(grid.path(Vector2i.ZERO, Vector2i.ZERO), [Vector2i.ZERO])
	b.position.x = 2
	expect_equal(EdgarLayoutGrid.from_layout(layout), null)
	a.doors.clear()
	expect_equal(grid.rooms.b.position, Vector2(3, 0))
	expect_equal(grid.rooms_within_hops(["a"], 1), {"a": 0, "b": 1})
	expect(grid.can_step(Vector2i(2, 1), Vector2i(3, 1)))


func test_small_rooms_keep_every_cell_at_large_world_offsets() -> void:
	var room := {"room": "A", "position": Vector2i(2, 3),
		"outline": [Vector2i.ZERO, Vector2i(3, 0), Vector2i(3, 3), Vector2i(0, 3)]}
	var offset := Vector2i(1 << 26, -(1 << 26))
	var expected: Array[Vector2i] = []
	for y in 3:
		for x in 3:
			expected.append(offset + Vector2i(2 + x, 3 + y))
	expect_equal(EdgarLayoutGrid.room_cells(room, offset), expected)
	var grid := EdgarLayoutGrid.from_layout({"rooms": [room]}, offset)
	expect(grid != null)
	if grid:
		expect_equal(grid.bounds, Rect2i(expected[0], Vector2i(3, 3)))
		expect_equal(grid.path(expected[0], expected[-1]).size(), 5)
	room.position += offset
	expect_equal(EdgarLayoutGrid.room_cells(room), expected)


func test_grid_offsets_cannot_wrap_rooms_across_integer_limits() -> void:
	var room := {"room": "A", "position": Vector2i(3, 3),
		"outline": [Vector2i.ZERO, Vector2i(3, 0), Vector2i(3, 3), Vector2i(0, 3)]}
	expect_empty(EdgarLayoutGrid.room_cells(room, Vector2i.MAX))
	room.position = Vector2i(-12, -12)
	expect_empty(EdgarLayoutGrid.room_cells(room, Vector2i.MIN))
	expect_not(EdgarRoomTransform2D.is_grid_point(Vector2(1.0e18, 1.0)))


func test_floor_rows_match_polygon_centers_across_all_room_transforms() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 31109
	var shapes: Array[PackedVector2Array] = [
		# A courtyard with an out-and-back seam, and a custom diagonal edge.
		PackedVector2Array([Vector2(0, 0), Vector2(8, 0), Vector2(8, 8), Vector2(0, 8),
			Vector2(0, 2), Vector2(2, 2), Vector2(2, 6), Vector2(6, 6), Vector2(6, 2),
			Vector2(2, 2), Vector2(0, 2)]),
		PackedVector2Array([Vector2(0, 0), Vector2(9, 0), Vector2(5, 4), Vector2(0, 5)]),
	]
	for i in 18:
		var outline := PackedVector2Array([Vector2.ZERO])
		var width := random.randi_range(1, 11)
		for x in width:
			var height := random.randi_range(1, 9)
			outline.append(Vector2(x, height))
			outline.append(Vector2(x + 1, height))
		outline.append(Vector2(width, 0))
		if i % 2:
			outline.append(Vector2.ZERO)
		shapes.append(outline)
	var offset := Vector2i(-65000001, 87000017)
	for shape in shapes:
		for basis: Transform2D in EdgarRoomTransform2D.BASES:
			var points := basis * shape
			var room := {"position": Vector2i(3, -2), "outline": points}
			var box := EdgarRoomTransform2D.bounds(points)
			var expected: Array[Vector2i] = []
			for y in range(box.position.y, box.end.y):
				for x in range(box.position.x, box.end.x):
					if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
						expected.append(offset + room.position + Vector2i(x, y))
			expect_equal(EdgarLayoutGrid.room_cells(room, offset), expected)


func test_room_hops_follow_doors_across_corridors_from_multiple_players() -> void:
	var gen := EdgarGodotGenerator.from_resource(VAULT)
	var grid := EdgarLayoutGrid.from_layout(gen.generate_layout_with_seed_injection(7))
	expect_empty(grid.rooms_within_hops([], 1))
	expect_empty(grid.rooms_within_hops(["Entry"], -1))
	expect_equal(grid.rooms_within_hops(["Entry", "Unknown", "Entry"], 0), {"Entry": 0})
	expect_equal(grid.rooms_within_hops(["Entry"], 1), {"Entry": 0, "Hall 1": 1, "Gallery": 1})
	expect_equal(grid.rooms_within_hops(["Hall 1"], 1), {"Hall 1": 0, "Entry": 1, "Gallery": 1})
	var team := grid.rooms_within_hops(["Entry", "Vault"], 2)
	expect_equal(team.Gallery, 1)
	expect_equal(team.Crypt, 1)
	expect_equal(team.Library, 2)
	expect_equal(team.Forge, 2)
	expect_not(team.has("Shrine"))
	var all := grid.rooms_within_hops(["Entry"], 1000)
	expect_equal(all.size(), grid.rooms.size())
	expect_equal(all.Vault, 4)
	var skip := func(door: Dictionary): return door.to_room == "Hall 2"
	var detour := grid.rooms_within_hops(["Entry"], 4, skip)
	expect_not(detour.has("Hall 2"))
	expect_equal(detour.Library, 4)
	expect_not(detour.has("Shrine"))


func test_incomplete_or_non_grid_rooms_do_not_create_partial_paths() -> void:
	var valid := {"room": "A", "position": Vector2i.ZERO,
		"outline": [Vector2i.ZERO, Vector2i(3, 0), Vector2i(3, 4), Vector2i(0, 4)]}
	var grid := EdgarLayoutGrid.from_layout({"rooms": [valid]})
	expect(grid != null)
	if grid:
		expect_equal(grid.cells.size(), 12)
	for invalid in [null, 42, {}, {"room": "B"}, {"room": "B", "position": Vector2.ZERO}]:
		expect_equal(EdgarLayoutGrid.from_layout({"rooms": [valid, invalid]}), null)
	for change in [{"doors": [null]}, {"doors": [{}]}, {"doors": "B"},
			{"doors": [{"from_room": 1, "to_room": "B"}]}, {"is_corridor": "false"},
			{"position": Vector2.INF}, {"position": Vector2(0.1, 0)}, {"outline": [null, 1, 2, 3]}]:
		expect_equal(EdgarLayoutGrid.from_layout({"rooms": [valid.merged(change, true)]}), null)
