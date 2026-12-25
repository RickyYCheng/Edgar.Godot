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
			{"position": Vector2.INF}, {"position": Vector2(0.1, 0)}, {"outline": [null, 1, 2, 3]}]:
		expect_equal(EdgarLayoutGrid.from_layout({"rooms": [valid.merged(change, true)]}), null)
