extends RefCounted

const GridPolygonPartitioning := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/grid_polygon_partitioning.gd")
const OrthogonalLineGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/orthogonal_line_grid_2d.gd")
const OrthogonalLineIntersection := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/orthogonal_line_intersection.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const PolygonGrid2DBuilder := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d_builder.gd")
const PolygonOverlap := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_overlap.gd")
const TransformationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/transformation_grid_2d.gd")

const Z := Vector2i.ZERO

class ReversedHit extends OrthogonalLineGrid2D:
	func intersection(other: OrthogonalLineGrid2D) -> OrthogonalLineGrid2D:
		var hit := super.intersection(other)
		return hit.switch_orientation() if hit else null

class OffsetLine extends OrthogonalLineGrid2D:
	var calls := 0

	func translated(offset: Vector2i) -> OrthogonalLineGrid2D:
		calls += 1
		var shift := offset + Vector2i(0, 2)
		return ReversedHit.new(from + shift, to + shift)

func _line(x: int, y: int, xx: int, yy: int) -> OrthogonalLineGrid2D:
	return OrthogonalLineGrid2D.new(Vector2i(x, y), Vector2i(xx, yy))

func _polygon(coords: Array) -> PolygonGrid2D:
	var builder := PolygonGrid2DBuilder.new()
	for i in range(0, coords.size(), 2):
		builder.add_point(coords[i], coords[i + 1])
	return builder.build()

func test_batch_intersections(check: Callable) -> void:
	var first: Array[OrthogonalLineGrid2D] = [_line(5,0,-3,0), _line(0,5,0,-4), _line(1,0,1,0)]
	var second: Array[OrthogonalLineGrid2D] = [_line(4,0,1,0), _line(1,-2,1,2), _line(0,3,0,3), _line(-7,0,-3,0)]
	for offset: Vector2i in [Vector2i.ZERO, Vector2i(-1,3), Vector2i(4,-2), Vector2i(12,12)]:
		var expected: Array[OrthogonalLineGrid2D] = []
		for a in first:
			for b in second:
				var hit := a.translated(offset).intersection(b)
				if hit:
					expected.append(hit)
		var actual := OrthogonalLineIntersection.get_intersections(first, second, offset)
		var same := expected.size() == actual.size()
		for i in mini(expected.size(), actual.size()):
			same = same and actual[i].equals(expected[i]) and actual[i].get_direction() == expected[i].get_direction()
		check.call(same, "Ordered batch vs scalar intersections at %s" % offset)

func test_batch_overrides(check: Callable) -> void:
	var custom := OffsetLine.new(Vector2i.ZERO, Vector2i(5,0))
	var hits := OrthogonalLineIntersection.get_intersections(
		[_line(0,0,5,0), custom, _line(5,2,5,3)], [_line(1,1,4,1), _line(2,3,5,3)], Vector2i(0,1))
	check.call(custom.calls == 1, "Translate each receiver once, not once per pair")
	check.call(hits.size() == 3 and hits[0].equals(_line(1,1,4,1)) and hits[1].equals(_line(5,3,2,3))
		and hits[2].equals(_line(5,3,5,3)), "Dispatch intersection on translated result in batch order")

func test_long_endpoint_cut(check: Callable) -> void:
	const N := 1 << 30
	var last := _line(N,0,N,0)
	var outside := _line(N+1,0,N+1,0)
	var parts := OrthogonalLineIntersection.remove_intersections([last, outside, _line(-N,0,N,0)])
	check.call(parts.size() == 3 and parts[0] == last and parts[1] == outside
		and parts[2].equals(_line(-N,0,N-1,0)), "Closed cut at 2^30 leaves 2^30 - 1")

func test_full_axis_spans(check: Callable) -> void:
	const LOW := -2147483648
	const HIGH := 2147483647
	for axis in 2:
		var a := Vector2i(-7,-7)
		a[axis] = LOW
		var b := a
		b[axis] = HIGH
		var step := Vector2i.RIGHT if axis == 0 else Vector2i.DOWN
		for backwards in [false,true]:
			var line := OrthogonalLineGrid2D.new(b,a) if backwards else OrthogonalLineGrid2D.new(a,b)
			var direction := -step if backwards else step
			check.call(line.is_valid and line.length == 4294967295 and line.get_direction_vector() == direction
				and line.contains(line.to) == line.length, "Full span direction %s" % direction)
			check.call(line.get_nth_point(line.length) == line.to and line.shrink(line.length - 1,0).from == line.to - direction,
				"Full span indexing and trim %s" % direction)
			var center := a
			center[axis] = 0
			var cuts: Array[OrthogonalLineGrid2D] = [OrthogonalLineGrid2D.new(a,a), OrthogonalLineGrid2D.new(b,b), OrthogonalLineGrid2D.new(center+step,center-step)]
			var parts := OrthogonalLineIntersection.partition_by_intersection(line, cuts)
			check.call(parts.size() == 2 and parts[0].equals(OrthogonalLineGrid2D.new(a+step,center-step*2))
				and parts[1].equals(OrthogonalLineGrid2D.new(center+step*2,b-step)), "Consecutive closed cuts %s" % direction)
			# Prove disjoint coverage by walking sorted intervals, without expanding 2^32 points.
			cuts.append(line)
			cuts.append(line)
			var union_parts := OrthogonalLineIntersection.remove_intersections(cuts)
			union_parts.sort_custom(func(x: OrthogonalLineGrid2D, y: OrthogonalLineGrid2D) -> bool: return mini(x.from[axis],x.to[axis]) < mini(y.from[axis],y.to[axis]))
			var cursor := LOW
			var exact := true
			for part in union_parts:
				exact = exact and part.is_valid and part.from[1-axis] == -7 and part.to[1-axis] == -7 \
					and mini(part.from[axis],part.to[axis]) == cursor
				cursor = maxi(part.from[axis],part.to[axis]) + 1
			check.call(exact and cursor == HIGH + 1, "Full disjoint union %s" % direction)

func test_closed_segment_cuts(check: Callable) -> void:
	var lines: Array[OrthogonalLineGrid2D] = [_line(1,-1,1,1), _line(4,0,4,0), _line(9,1,7,1),
		_line(6,0,0,0), _line(5,0,8,0), _line(0,0,6,0)]
	var parts := OrthogonalLineIntersection.remove_intersections(lines)
	var expected: Array[OrthogonalLineGrid2D] = [lines[0], lines[1], lines[2], _line(0,0,0,0),
		_line(2,0,3,0), _line(5,0,6,0), _line(7,0,8,0)]
	var same := parts.size() == expected.size()
	for i in mini(parts.size(), expected.size()):
		same = same and parts[i].equals(expected[i])
	check.call(same, "Multiple cuts, disjoint reversed line, shared endpoints and duplicate coverage")

	var split := OrthogonalLineIntersection.remove_intersections([_line(1,0,1,0), _line(2,0,0,0)])
	check.call(split.size() == 3 and split[1].get_direction_vector() == Vector2i.LEFT
		and split[2].get_direction_vector() == Vector2i.LEFT, "A cut through a reversed segment preserves singleton facing")

# Edgar.GeneralAlgorithmsTests: IntVector2Tests, OrthogonalLineTests, OrthogonalLineIntersectionTests
func test_lines(check: Callable) -> void:
	var transformed := [Vector2i(1,2), Vector2i(2,-1), Vector2i(-1,-2), Vector2i(-2,1),
		Vector2i(1,-2), Vector2i(-1,2), Vector2i(2,1), Vector2i(-2,-1)]
	for i in transformed.size():
		check.call(TransformationGrid2D.transform(Vector2i(1,2), i) == transformed[i], "Transform_CorrectlyTransforms %d" % i)
	var top := _line(2,2,2,4)
	var right := _line(5,3,8,3)
	var up := [Vector2i(2,2), Vector2i(2,3), Vector2i(2,4)]
	var across := [Vector2i(5,3), Vector2i(6,3), Vector2i(7,3), Vector2i(8,3)]
	check.call(top.get_points() == up and top.get_direction() == OrthogonalLineGrid2D.Direction.TOP, "GetPoints_Top")
	check.call(right.get_points() == across and right.get_direction() == OrthogonalLineGrid2D.Direction.RIGHT, "GetPoints_Right")
	up.reverse()
	across.reverse()
	check.call(top.switch_orientation().get_points() == up and top.switch_orientation().get_direction() == OrthogonalLineGrid2D.Direction.BOTTOM, "GetPoints_Bottom")
	check.call(right.switch_orientation().get_points() == across and right.switch_orientation().get_direction() == OrthogonalLineGrid2D.Direction.LEFT, "GetPoints_Left")
	var line := _line(0,0,5,0)
	check.call(line.shrink(1,2).equals(_line(1,0,3,0)) and _line(0,0,0,6).shrink(2,1).equals(_line(0,2,0,5)), "Shrink_Valid")
	check.call(not line.shrink(3) and not _line(0,0,-6,0).shrink(4,3), "Shrink_Invalid")
	check.call(line.rotate(90).equals(_line(0,0,0,-5)) and line.rotate(-270).equals(line.rotate(90)), "Rotate_ReturnsRotated")
	check.call(not line.rotate(1) and not line.rotate(15) and not line.rotate(-181), "Rotate_InvalidDegrees")
	check.call(OrthogonalLineGrid2D.rotate_direction(OrthogonalLineGrid2D.Direction.RIGHT, 90) == OrthogonalLineGrid2D.Direction.BOTTOM and OrthogonalLineGrid2D.rotate_direction(OrthogonalLineGrid2D.Direction.BOTTOM,-180) == OrthogonalLineGrid2D.Direction.TOP, "RotateDirection")
	line = _line(4,2,10,2)
	check.call(line.contains(Vector2i(4,2)) == 0 and line.contains(Vector2i(7,2)) == 3 and line.contains(Vector2i(10,2)) == 6, "Contains_Inside")
	check.call(line.contains(Vector2i(3,2)) == -1 and line.contains(Vector2i(12,2)) == -1, "Contains_Outside")
	for angle in [0, 90]:
		var a := _line(1,1,5,1).rotate(angle)
		var b := _line(5,1,10,1).rotate(angle)
		var c := _line(3,-2,3,5).rotate(angle)
		check.call(not a.intersection(_line(1,2,5,2).rotate(angle)) and not a.intersection(_line(6,1,8,1).rotate(angle)), "Parallel disjoint %d" % angle)
		check.call(a.intersection(b).from == a.to and b.intersection(a).to == a.to, "Intersection endpoint %d" % angle)
		check.call(c.intersection(a).from == TransformationGrid2D.rotate(Vector2i(3,1), angle) and c.intersection(a).length == 0, "Perpendicular intersection %d" % angle)
		check.call(_line(3,2,10,2).rotate(angle).intersection(_line(7,2,13,2).rotate(angle)).equals(_line(7,2,10,2).rotate(angle).get_normalized()), "Collinear overlap %d" % angle)
	var cut := OrthogonalLineIntersection.partition_by_intersection(line, [_line(8,2,8,2), _line(6,2,6,2)])
	check.call(cut.size() == 3 and cut[0].equals(_line(4,2,5,2)) and cut[1].equals(_line(7,2,7,2)) and cut[2].equals(_line(9,2,10,2)), "PartitionByIntersection_TwoPointsReversed")
	check.call(OrthogonalLineIntersection.partition_by_intersection(line, [_line(6,2,8,2), _line(7,2,9,2)]).is_empty(), "PartitionByIntersection_Overlapping")

# GridPolygonTests, GridPolygonUtilsTests, GridPolygonPartitioningTests
func test_polygons(check: Callable) -> void:
	var square := _polygon([0,0,0,3,3,3,3,0])
	var shifted := _polygon([3,0,0,0,0,3,3,3])
	check.call(square.equals(PolygonGrid2D.get_square(3)) and not square.equals(shifted) and square.equals(shifted.normalized()), "Ordered equality and normalization")
	check.call(square.scale(Vector2i(2,3)).equals(PolygonGrid2D.get_rectangle(6,9)), "Scale")
	check.call(square.translated(Vector2i(-3,5)).equals(_polygon([-3,5,-3,8,0,8,0,5])), "Translation")
	check.call(PolygonGrid2D.get_square(4).rotate(180).equals(_polygon([0,0,0,-4,-4,-4,-4,0])), "Rotate_Square")
	check.call(PolygonGrid2D.get_rectangle(2,5).rotate(270).equals(_polygon([0,0,-5,0,-5,2,0,2])), "Rotate_Rectangle")
	for invalid: Array in [[0,0,0,5], [0,0,0,5,5,5], [0,0,0,5,3,4,4,0], [0,0,3,0,3,2,0,2,0,4],
			[3,0,3,3,0,3,0,0], [6,0,6,3,3,3,3,6,0,6,0,0]]:
		check.call(not _polygon(invalid), "Invalid polygon %s" % [invalid])
	var rect := PolygonGrid2D.get_rectangle(2,1)
	var expected := [[0,0,0,1,2,1,2,0], [0,0,1,0,1,-2,0,-2], [0,0,0,-1,-2,-1,-2,0], [0,0,-1,0,-1,2,0,2],
		[0,0,2,0,2,-1,0,-1], [0,0,-2,0,-2,1,0,1], [0,0,0,2,1,2,1,0], [0,0,0,-2,-1,-2,-1,0]]
	var all := rect.get_all_transformations()
	for i in 8:
		check.call(all.size() == 8 and all[i].equals(_polygon(expected[i])), "Transform polygon %d" % i)
	var corner := _polygon([0,0,0,6,3,6,3,3,7,3,7,0])
	check.call(corner.bounding_rectangle.a == Z and corner.bounding_rectangle.b == Vector2i(7,6), "BoundingRectangle")
	var beam := _polygon([0,0,0,3,-1,3,-1,5,5,5,5,3,4,3,4,0,5,0,5,-2,-1,-2,-1,0])
	var complex := _polygon([2,0,2,1,1,1,1,2,0,2,0,7,1,7,1,8,2,8,2,9,7,9,7,8,8,8,8,7,9,7,9,2,8,2,8,1,7,1,7,0])
	for case: Array in [[_plus(), 3, 20], [corner, 2, 30], [beam, 3, 36], [complex, 5, 69]]:
		var correct := true
		for shape: PolygonGrid2D in case[0].get_all_rotations():
			var area := 0
			for part in shape.get_rectangles():
				area += part.area
			correct = correct and shape.get_rectangles().size() == case[1] and area == case[2]
		check.call(correct, "GetPartitions area %d" % case[2])
	var edges: Array[Vector2i] = [Vector2i(0,2), Vector2i(0,3), Vector2i(1,3), Vector2i(1,4)]
	check.call(GridPolygonPartitioning.bipartite_vertex_cover(2,3,edges) == [[0,1],[]] and GridPolygonPartitioning.bipartite_independent_set(2,3,edges) == [2,3,4], "VertexCover 2+3")
	edges = [Vector2i(0,4), Vector2i(1,4), Vector2i(1,5), Vector2i(2,5), Vector2i(3,5)]
	check.call(GridPolygonPartitioning.bipartite_vertex_cover(4,2,edges) == [[],[4,5]] and GridPolygonPartitioning.bipartite_independent_set(4,2,edges) == [0,1,2,3], "VertexCover 4+2")

func _plus() -> PolygonGrid2D:
	return _polygon([0,2,0,4,2,4,2,6,4,6,4,4,6,4,6,2,4,2,4,0,2,0,2,2])

# GridPolygonOverlapTests
func test_wide_sweeps(check: Callable) -> void:
	const LOW := -2147483648
	const HIGH := 2147483647
	var square := PolygonGrid2D.get_square(3)
	var fixed := square.translated(Vector2i(8,0))
	# The first forbidden translation, x=6, is exactly 2^31 steps from the start.
	var path := _line(-2147483642,0,30,0)
	var parts := PolygonOverlap.remove_overlapping(square, fixed, [path])
	check.call(parts.size() == 2 and parts[0].equals(_line(-2147483642,0,5,0))
		and parts[1].equals(_line(11,0,30,0)), "Wide sweep retains the legal prefix and suffix")
	check.call(PolygonOverlap.overlap_along_line(square, fixed, path) == [[Vector2i(6,0),true],[Vector2i(11,0),false]],
		"Wide sweep events use relative indices beyond INT32_MAX")
	check.call(PolygonOverlap.overlap_along_line(square, fixed, _line(LOW,0,11,0)) == [[Vector2i(6,0),true],[Vector2i(11,0),false]],
		"Wide sweep retains the lone touching endpoint")
	var touch := PolygonOverlap.remove_overlapping(square, fixed, [_line(11,0,10,0)])
	check.call(touch.size() == 1 and touch[0].from == Vector2i(11,0) and touch[0].length == 0
		and touch[0].get_direction_vector() == Vector2i.LEFT, "Touching singleton retains the incoming direction")
	fixed = square.translated(Vector2i(0,-8))
	path = _line(0,HIGH,0,LOW)
	parts = PolygonOverlap.remove_overlapping(square, fixed, [path])
	check.call(parts.size() == 2 and parts[0].equals(_line(0,HIGH,0,-5))
		and parts[1].equals(_line(0,-11,0,LOW)), "Full-span negative vertical sweep preserves orientation")
	check.call(PolygonOverlap.overlap_along_line(square, fixed, path) == [[Vector2i(0,-6),true],[Vector2i(0,-11),false]],
		"Negative vertical events follow traversal order")
	fixed = _polygon([0,0,0,8,10,8,10,0,7,0,7,5,3,5,3,0]).translated(Vector2i(-20,0))
	path = _line(HIGH,0,LOW,0)
	parts = PolygonOverlap.remove_overlapping(square, fixed, [path])
	check.call(parts.size() == 3 and parts[0].equals(_line(HIGH,0,-10,0))
		and parts[1].equals(_line(-16,0,-17,0)) and parts[2].equals(_line(-23,0,LOW,0)),
		"Full-span sweep keeps the gap between two forbidden intervals")
	check.call(PolygonOverlap.overlap_along_line(square, fixed, path) == [[Vector2i(-11,0),true],[Vector2i(-16,0),false],
		[Vector2i(-18,0),true],[Vector2i(-23,0),false]], "Two wide intervals in reverse order")

func test_overlap(check: Callable) -> void:
	var plus := _plus()
	var corner := _polygon([0,0,0,6,3,6,3,3,6,3,6,0])
	var big := PolygonGrid2D.get_square(6)
	var small := PolygonGrid2D.get_square(3)
	var rect := PolygonGrid2D.get_rectangle(2,3)
	check.call(PolygonOverlap.do_overlap(corner,Z,small,Vector2i(3,0)) and PolygonOverlap.do_overlap(plus,Z,rect,Vector2i(3,4)), "OverlappingPolygons")
	check.call(not PolygonOverlap.do_overlap(corner.rotate(90),Z,small,Z) and not PolygonOverlap.do_overlap(plus,Z,rect,Vector2i(4,4)), "NonOverlappingPolygons")
	check.call(PolygonOverlap.overlap_area(big,Z,PolygonGrid2D.get_rectangle(2,8),Vector2i(7,2)) == 0, "NonTouching")
	check.call(PolygonOverlap.overlap_area(big,Z,small,Vector2i(2,-1)) == 6, "OverlapArea_TwoSquares")
	check.call(PolygonOverlap.overlap_area(PolygonGrid2D.get_rectangle(4,6),Z,PolygonGrid2D.get_rectangle(5,3),Vector2i(1,2)) == 9, "OverlapArea_TwoRectangles")
	for y in [0,-3,-2]:
		check.call(PolygonOverlap.do_touch(big,Z,small,Vector2i(6,y)) and not PolygonOverlap.do_overlap(big,Z,small,Vector2i(6,y)), "Touch_TwoSquares %d" % y)
	check.call(PolygonOverlap.do_have_minimum_distance(big,Z,small,Vector2i(10,10),4) and not PolygonOverlap.do_have_minimum_distance(big,Z,small,Vector2i(10,10),5)
		and not PolygonOverlap.do_have_minimum_distance(big,Z,small,Vector2i(3,3),0), "MinimumDistance_TwoSquares")
	for angle in PolygonGrid2D.POSSIBLE_ROTATIONS:
		var a := corner.rotate(angle)
		var b := small.rotate(angle)
		check.call(PolygonOverlap.overlap_area(plus.rotate(angle),Z,b,TransformationGrid2D.rotate(Vector2i(3,3),angle)) == 5, "PlusShapeAndSquare %d" % angle)
		var pos := TransformationGrid2D.rotate(Vector2i(4,3),angle)
		check.call(PolygonOverlap.do_touch(a,Z,b,pos,2) and not PolygonOverlap.do_touch(a,Z,b,pos,3), "Touch_TwoPolygons %d" % angle)
		pos = TransformationGrid2D.rotate(Vector2i(6,6),angle)
		check.call(PolygonOverlap.do_have_minimum_distance(a,Z,b,pos,3) and not PolygonOverlap.do_have_minimum_distance(a,Z,b,pos,4), "MinimumDistance_TwoPolygons %d" % angle)
	var square := PolygonGrid2D.get_square(5)
	var vertical := _line(0,0,0,10)
	var complex := _polygon([0,0,0,8,8,8,8,2,6,2,6,6,2,6,2,0])
	for case: Array in [
		[square, rect.translated(Vector2i(10,10)), _line(0,0,10,0), []],
		[square, rect.translated(Vector2i(0,8)), vertical, [[Vector2i(0,4),true]]],
		[square, rect, vertical, [[Z,true], [Vector2i(0,3),false]]],
		[square, rect.translated(Vector2i(0,-3)), vertical, []],
		[big, corner, _line(-2,3,5,3), [[Vector2i(-2,3),true], [Vector2i(3,3),false]]],
		[big, corner, _line(3,5,3,-2), [[Vector2i(3,2),true]]],
		[big, _polygon([0,0,0,6,6,6,6,3,3,3,3,0]), _line(3,2,3,-5), [[Vector2i(3,2),true],[Vector2i(3,-3),false]]],
		[corner, corner, _line(-3,-5,-3,2), [[Vector2i(-3,-2),true]]],
		[corner, _polygon([0,0,0,9,3,9,3,3,6,3,6,0]), _line(3,8,3,-2), [[Vector2i(3,2),true]]],
		[corner, corner, _line(3,5,3,-2), [[Vector2i(3,2),true]]],
		[plus, complex, _line(0,-2,15,-2), [[Vector2i(0,-2),true],[Vector2i(2,-2),false],[Vector2i(3,-2),true],[Vector2i(6,-2),false]]]]:
		check.call(PolygonOverlap.overlap_along_line(case[0], case[1], case[2]) == case[3], "OverlapAlongLine %s %s" % [case[2].from, case[3]])


# The same outlines are used by Edgar.Aot and Edgar.GDExtension.
func test_shared_boundary_and_limit_room(check: Callable) -> void:
	for coords in [
		[0, 0, 0, 2, 2, 2, 2, 0, 0, 0],
		[0, 0, 0, 4, 4, 4, 4, 1, -1, 1, -1, 0],
		[0, 0, 0, 4, 4, 4, 4, 1, 0, 1, 0, 2, 2, 2, 2, 0],
		[0, 0, 0, 2, 2, 2, 2, 0, 0, 0, 0, -2, -2, -2, -2, 0],
		[0, 0, 0, 3, 4, 3, 4, 0, 0, 0, -1, 0, -1, -1, 0, -1],
		[0, 0, 1, 0, 1, 1, 0, 1, 0, 0, -1, 0, -1, 6, 5, 6, 5, 5, 4, 5, 4, 4, 5, 4, 5, 5, 6, 5, 6, -1, 0, -1],
	]:
		check.call(not _polygon(coords), "Reject intersecting contours %s" % [coords])
	var offset_high := Vector2i(5, (1 << 30) - 4)
	check.call(PolygonGrid2D.get_square(8).translated(offset_high).bounding_rectangle.a == offset_high, "Translated winding")
	var large := _polygon([-1500000000,-1500000000, -1500000000,1500000000, 1500000000,1500000000, 1500000000,-1500000000])
	check.call(large != null, "Winding independent of signed double-area overflow")
	var boundary := _polygon([0,0, 70,0, 70,60, 0,60, 0,0, -1,0, -1,61, 71,61, 71,-1, 0,-1])
	var vertices := boundary.get_points()
	var offset := Vector2i(35, -41)
	for start in vertices.size():
		var ring := PolygonGrid2D.new(vertices.slice(start) + vertices.slice(0, start))
		for op in TransformationGrid2D.get_all():
			var wall := ring.transform(op).translated(offset)
			var covered := {}
			var valid := wall.error.is_empty()
			for part in wall.get_rectangles():
				for x in range(part.a.x, part.b.x):
					for y in range(part.a.y, part.b.y):
						var cell := Vector2i(x, y)
						valid = valid and not covered.has(cell)
						covered[cell] = true
			for x in range(-1, 71):
				for y in range(-1, 61):
					var expected := (x in [-1, 70] or y in [-1, 60]) and (x != -1 or y != -1)
					var a := TransformationGrid2D.transform(Vector2i(x, y), op)
					var b := TransformationGrid2D.transform(Vector2i(x + 1, y + 1), op)
					valid = valid and covered.has(a.min(b) + offset) == expected
			check.call(valid and covered.size() == 263, "Limit room start %d transform %d" % [start, op])
