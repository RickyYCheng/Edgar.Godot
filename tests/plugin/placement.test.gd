# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest


func test_all_operations_with_nonzero_template_origin() -> void:
	var source := Rect2i(-3, 7, 4, 6)
	var destination := Rect2i(100, 200, 4, 6)
	# A cell one column right and two rows down from the template's top left.
	var expected := [Vector2i(1, 2), Vector2i(2, 2), Vector2i(2, 3), Vector2i(3, 1),
		Vector2i(1, 3), Vector2i(2, 2), Vector2i(2, 1), Vector2i(3, 2)]
	for op in 8:
		var mapping := EdgarRoomTransform2D.new(source, destination, op, Vector2(-100, -200))
		expect_equal(mapping.cell(Vector2i(-2, 9)), expected[op])
		expect_equal(mapping.point(Vector2(-1.5, 9.5)), Vector2(expected[op]) + Vector2(0.5, 0.5))
		var cells := {}
		for y in range(7, 13):
			for x in range(-3, 1):
				cells[mapping.cell(Vector2i(x, y))] = true
		expect_equal(cells.size(), 24)
		expect(cells.has(Vector2i.ZERO))
		expect(cells.has(Vector2i(5, 3) if op in [1, 3, 6, 7] else Vector2i(3, 5)))


func test_integer_placements_match_layout_cells_far_from_the_origin() -> void:
	var local := PackedVector2Array([Vector2(1, 2), Vector2(4, 2), Vector2(4, 4), Vector2(1, 4)])
	var far := Vector2i((1 << 26) + 3, -(1 << 26) - 5)
	var room := {"room": "Remote", "position": far, "outline": local}
	var grid := EdgarLayoutGrid.from_layout({"rooms": [room]})
	var world := EdgarRoomTransform2D.bounds(local, far)
	expect_equal(world, grid.bounds)
	for op in 8:
		var size := Vector2i(2, 3) if op in [1, 3, 6, 7] else Vector2i(3, 2)
		var source := Rect2i(-far, size)
		var mapping := EdgarRoomTransform2D.new(source, world, op)
		var cells := {}
		for y in size.y:
			for x in size.x:
				var cell := mapping.cell(source.position + Vector2i(x, y))
				expect_equal(grid.room_at(cell), "Remote")
				cells[cell] = true
		expect_equal(cells.size(), grid.cells.size())


func test_fractional_offsets_and_custom_transforms_map_cell_centers() -> void:
	var source := Rect2i(-3, 4, 5, 7)
	var target := Rect2i(10, 20, 7, 5)
	for op in 8:
		for offset in [Vector2(0.5, -0.5), Vector2(-0.75, 0.25), Vector2(3.25, -5.75)]:
			var mapping := EdgarRoomTransform2D.new(source, target, op, offset)
			var cell := Vector2i(-2, 6)
			var center := Vector2(cell) + Vector2(0.5, 0.5)
			expect_equal(mapping.cell(cell), Vector2i(mapping.point(center).floor()))
			mapping.transform = Transform2D(0.3, Vector2(-12, 18))
			expect_equal(mapping.cell(cell), Vector2i(mapping.point(center).floor()))
