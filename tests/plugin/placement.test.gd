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
