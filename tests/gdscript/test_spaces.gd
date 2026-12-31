extends RefCounted

const ConfigurationSpaceDirection := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/configuration_space_direction.gd")
const ConfigurationSpaceGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/configuration_space_grid_2d.gd")
const ConfigurationSpacesGenerator := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/configuration_spaces_generator.gd")
const DoorLineGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_line_grid_2d.gd")
const DoorType := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_type.gd")
const DoorUtils := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_utils.gd")
const ManualDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/manual_door_mode_grid_2d.gd")
const OrthogonalLineGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/orthogonal_line_grid_2d.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const PolygonGrid2DBuilder := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d_builder.gd")
const RoomTemplateGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_template_grid_2d.gd")
const SimpleDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/simple_door_mode_grid_2d.gd")
const TransformationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/transformation_grid_2d.gd")

const F := preload("fixtures.gd")
const D := OrthogonalLineGrid2D.Direction
var factory := ConfigurationSpacesGenerator.new()

func test_position_rng_history(check: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	var reference := RandomNumberGenerator.new()
	rng.seed = 5781
	reference.seed = rng.seed
	var space := ConfigurationSpaceGrid2D.new([
		OrthogonalLineGrid2D.new(Vector2i(3,2), Vector2i(1,2)),
		OrthogonalLineGrid2D.new(Vector2i(0,-1), Vector2i(0,0))])
	var points := [Vector2i(3,2), Vector2i(2,2), Vector2i(1,2), Vector2i(0,-1), Vector2i.ZERO]
	var same := true
	for i in 16:
		var expected: Vector2i = points[reference.randi_range(0, 4)]
		same = same and space.get_random_position(rng) == expected and rng.state == reference.state
	check.call(same, "Ordinary segmented space preserves positions and RNG consumption")
	var last := OrthogonalLineGrid2D.new(Vector2i.ZERO, Vector2i(2147483647,0))
	var point := ConfigurationSpaceGrid2D.new([last]).get_random_position(rng)
	check.call(point == Vector2i(reference.randi_range(0, 2147483647),0) and rng.state == reference.state,
		"Largest signed upper bound retains randi_range")

func test_wide_random_positions(check: Callable) -> void:
	const LOW := -2147483648
	const HIGH := 2147483647
	var rng := RandomNumberGenerator.new()
	rng.seed = 5781
	var wide := OrthogonalLineGrid2D.new(Vector2i(LOW,17), Vector2i(0,17))
	var space := ConfigurationSpaceGrid2D.new([wide])
	check.call(space.contains(space.get_random_position(rng)), "2^31 span never yields a negative index")
	var reverse := OrthogonalLineGrid2D.new(Vector2i(23,HIGH), Vector2i(23,LOW))
	space = ConfigurationSpaceGrid2D.new([reverse])
	var reference := RandomNumberGenerator.new()
	reference.state = rng.state
	var same := true
	for i in 16:
		var expected := Vector2i(23, HIGH - reference.randi())
		same = same and space.get_random_position(rng) == expected
	check.call(same and rng.state == reference.state, "Full reversed axis samples all 32 index bits")
	space = ConfigurationSpaceGrid2D.new([reverse, wide])
	var valid := true
	var seen := 0
	for i in 32:
		var point := space.get_random_position(rng)
		valid = valid and space.contains(point)
		if wide.contains(point) >= 0:
			seen |= 1
		if reverse.contains(point) > HIGH:
			seen |= 2
	check.call(valid and seen == 3, "More than 2^32 points: reach both the high index and the next segment")

func _line(a: int, b: int, c: int, d: int, length: int, direction: int = 0) -> DoorLineGrid2D:
	return DoorLineGrid2D.new(OrthogonalLineGrid2D.new(Vector2i(a, b), Vector2i(c, d), direction), length)

func _matches(space: ConfigurationSpaceGrid2D, intervals: Array) -> bool:
	if not space:
		return false
	var expected: Dictionary = {}
	for span: Array in intervals:
		for x in range(mini(span[0], span[2]), maxi(span[0], span[2]) + 1):
			for y in range(mini(span[1], span[3]), maxi(span[1], span[3]) + 1):
				expected[Vector2i(x, y)] = true
	for line in space.lines:
		for point in line.get_points():
			if not expected.erase(point):
				printerr("Unexpected or duplicate point: ", point)
				return false
	if not expected.is_empty():
		printerr("Missing points: ", expected.keys())
	return expected.is_empty()

# Edgar.Tests/Core/Doors and GraphBasedGenerator/Grid2D/ManualDoorModeGrid2DTests
func test_doors(check: Callable) -> void:
	var rect := PolygonGrid2D.get_rectangle(3, 5)
	for case: Array in [
		[1, 0, [_line(0,0,0,4,1), _line(0,5,2,5,1), _line(3,5,3,1,1), _line(3,0,1,0,1)]],
		[1, 1, [_line(0,1,0,3,1), _line(1,5,1,5,1,D.RIGHT), _line(3,4,3,2,1), _line(2,0,2,0,1,D.LEFT)]],
		[1, 2, [_line(0,2,0,2,1,D.TOP), _line(3,3,3,3,1,D.BOTTOM)]],
		[2, 0, [_line(0,0,0,3,2), _line(0,5,1,5,2), _line(3,5,3,2,2), _line(3,0,2,0,2)]],
		[0, 0, [_line(0,0,0,5,0), _line(0,5,3,5,0), _line(3,5,3,0,0), _line(3,0,0,0,0)]]]:
		var expected: Array[DoorLineGrid2D] = []
		expected.assign(case[2])
		var actual := SimpleDoorModeGrid2D.new(case[0], case[1]).get_doors(rect)
		check.call(DoorUtils.equivalent(actual, expected), "OverlapModeHandler %d/%d" % [case[0], case[1]])
	var corners := ManualDoorModeGrid2D.new([F.door(0,0,0,0), F.door(0,5,0,5), F.door(3,5,3,5), F.door(3,0,3,0)])
	check.call(DoorUtils.equivalent(corners.get_doors(rect), [
		_line(0,0,0,0,0,D.LEFT), _line(0,0,0,0,0,D.TOP), _line(0,5,0,5,0,D.TOP), _line(0,5,0,5,0,D.RIGHT),
		_line(3,5,3,5,0,D.RIGHT), _line(3,5,3,5,0,D.BOTTOM), _line(3,0,3,0,0,D.BOTTOM), _line(3,0,3,0,0,D.LEFT)]), "LengthZeroCorners")
	var inside := ManualDoorModeGrid2D.new([F.door(0,1,0,1), F.door(1,5,1,5), F.door(3,4,3,4), F.door(2,0,2,0)])
	check.call(DoorUtils.equivalent(inside.get_doors(rect), [_line(0,1,0,1,0,D.TOP), _line(1,5,1,5,0,D.RIGHT),
		_line(3,4,3,4,0,D.BOTTOM), _line(2,0,2,0,0,D.LEFT)]), "LengthZeroInside")
	var merged := DoorUtils.merge_door_lines([_line(1,0,2,0,2), _line(3,0,5,0,2), _line(-3,0,0,0,1),
		_line(-3,0,0,0,2), _line(0,0,0,3,2), _line(0,-2,0,-1,2)])
	check.call(DoorUtils.equivalent(merged, [_line(-3,0,0,0,1), _line(-3,0,5,0,2), _line(0,-2,0,3,2)]), "MergeDoorLines")
	var square := PolygonGrid2D.get_square(10)
	var manual := ManualDoorModeGrid2D.new([_line(0,2,0,6,2), _line(10,2,10,6,2), _line(2,0,6,0,2), _line(2,10,6,10,2)])
	check.call(DoorUtils.equivalent(manual.get_doors(square), SimpleDoorModeGrid2D.new(2,2).get_doors(square)), "EquivalentToSimpleMode")
	for case: Array in [
		["shared endpoint", _line(0,0,0,2,1), _line(0,2,0,4,1)],
		["overlap", _line(0,0,0,2,1), _line(0,1,0,2,1)],
		["duplicate", _line(0,2,0,4,1), _line(0,2,0,4,1)],
		["undirected", _line(0,0,0,0,1)],
		["outside", F.door(1,1,1,3)],
		["overhang", _line(0,2,0,9,2)]]:
		var mode := ManualDoorModeGrid2D.new(case.slice(1))
		check.call(mode.get_doors(square).is_empty() and not mode.error.is_empty(), "ManualDoorMode rejects " + case[0])
	var corner := ManualDoorModeGrid2D.new([_line(0,0,0,0,0)])
	check.call(DoorUtils.equivalent(corner.get_doors(square), [_line(0,0,0,0,0,D.TOP), _line(0,0,0,0,0,D.LEFT)]), "CornerDoorLine")
	var directed := ManualDoorModeGrid2D.new([_line(0,0,0,0,2,D.TOP)])
	check.call(DoorUtils.equivalent(directed.get_doors(square), [_line(0,0,0,0,2,D.TOP)]), "DirectedZeroLength_Corner")

# Edgar.Tests/Core/ConfigurationSpaces/ConfigurationSpacesGeneratorTests
func test_instances(check: Callable) -> void:
	var square := PolygonGrid2D.get_square(10)
	var simple := SimpleDoorModeGrid2D.new(1, 0)
	for offset: Vector2i in [Vector2i.ZERO, Vector2i(5, 5)]:
		var template := RoomTemplateGrid2D.new(square.translated(offset), simple)
		var shapes := factory.get_room_template_instances(template)
		check.call(shapes.size() == 1 and shapes[0].room_template == template and shapes[0].room_shape.equals(square)
			and shapes[0].transformations == [0], "SquareIdentity %s" % offset)
	var all := TransformationGrid2D.get_all()
	var rotations := TransformationGrid2D.get_rotations()
	var symmetric := factory.get_room_template_instances(RoomTemplateGrid2D.new(square, simple, "Square", -1, all))
	check.call(symmetric.size() == 1 and symmetric[0].transformations == all and symmetric[0].room_shape.equals(square), "SquareAllTransformations")
	var one := ManualDoorModeGrid2D.new([F.door(0, 0, 1, 0)])
	var points := [Vector2i(1,0), Vector2i(0,9), Vector2i(9,10), Vector2i(10,1), Vector2i(0,10), Vector2i(10,0), Vector2i.ZERO, Vector2i(10,10)]
	for operations: Array[int] in [rotations, all]:
		var shapes := factory.get_room_template_instances(RoomTemplateGrid2D.new(square, one, "One", -1, operations))
		var correct := shapes.size() == operations.size()
		for shape in shapes:
			var door := shape.door_lines[0]
			correct = correct and shape.transformations.size() == 1 and shape.door_lines.size() == 1 and shape.room_shape.equals(square) \
				and door.length == 1 and door.line.length == 0 and door.line.from == points[shape.transformations[0]]
		check.call(correct, "SquareOneDoor %d" % operations.size())
	var rect := PolygonGrid2D.get_rectangle(5, 10)
	var variants := factory.get_room_template_instances(RoomTemplateGrid2D.new(rect, simple, "Rect", -1, rotations))
	check.call(variants.size() == 2 and variants[0].room_shape.equals(rect) and variants[1].room_shape.equals(PolygonGrid2D.get_rectangle(10, 5)), "RectangleAllRotations")

func test_corridors(check: Callable) -> void:
	var room := PolygonGrid2D.get_square(5)
	var simple := SimpleDoorModeGrid2D.new(1, 0)
	var h := F.hallway(2)
	var v := ManualDoorModeGrid2D.new([F.door(1,0,0,0), F.door(0,2,1,2)])
	var horizontal := [[-7,-4,-7,4], [7,-4,7,4]]
	var vertical := [[-4,-7,4,-7], [-4,7,4,7]]
	var space := factory.get_configuration_space_over_corridor(room, simple, room, simple, h.outline, h.doors)
	check.call(_matches(space, horizontal), "HorizontalCorridor")
	space = factory.get_configuration_space_over_corridor(room, simple, room, simple, PolygonGrid2D.get_rectangle(1, 2), v)
	check.call(_matches(space, vertical), "VerticalCorridor")
	var basic := factory.get_room_template_instances(RoomTemplateGrid2D.new(room, simple))[0]
	space = factory.get_configuration_space_over_corridors(basic, basic, factory.get_room_template_instances(h))
	check.call(_matches(space, horizontal + vertical), "HorizontalVerticalCorridors")
	var all := TransformationGrid2D.get_all()
	var wide := [[-7,-5,-7,5], [7,-5,7,5], [-5,-7,5,-7], [-5,7,5,7]]
	var point := ManualDoorModeGrid2D.new([F.door(1,0,1,0), F.door(1,2,1,2)])
	var hall := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(2), point, "Point", -1, all)
	var zero := factory.get_room_template_instances(RoomTemplateGrid2D.new(room, SimpleDoorModeGrid2D.new(0,0)))[0]
	space = factory.get_configuration_space_over_corridors(zero, zero, factory.get_room_template_instances(hall))
	check.call(_matches(space, wide), "SquareCorridorLengthZero")
	hall.allowed_transformations = [1]
	var thin := factory.get_room_template_instances(RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(5,4), SimpleDoorModeGrid2D.new(0,2)))[0]
	space = factory.get_configuration_space_over_corridors(thin, thin, factory.get_room_template_instances(hall))
	check.call(_matches(space, [[-7,0,-7,0], [7,0,7,0]]), "DegeneratedLines")
	var entries := [F.door(0,0,1,0), F.door(1,0,2,0), F.door(0,2,1,2), F.door(1,2,2,2)]
	for i in 2:
		var square := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(2), ManualDoorModeGrid2D.new(entries), "Hall", -1, all)
		space = factory.get_configuration_space_over_corridors(basic, basic, factory.get_room_template_instances(square))
		check.call(_matches(space, wide), "SquareCorridor door lengths %d" % (i + 1))
		entries.append_array([F.door(0,0,0,2), F.door(2,0,2,2)])
	var elbow := PolygonGrid2DBuilder.new().add_point(0,1).add_point(0,2).add_point(2,2).add_point(2,0).add_point(1,0).add_point(1,1).build()
	var bent := ManualDoorModeGrid2D.new([F.door(0,1,0,2), F.door(2,0,1,0)])
	space = factory.get_configuration_space_over_corridor(room, simple, room, simple, elbow, bent)
	check.call(_matches(space, [[-6,2,-6,6], [-5,2,-5,6], [-6,6,-2,6], [-6,5,-2,5],
		[2,-6,6,-6], [2,-5,6,-5], [5,-2,5,-6], [6,-2,6,-6]]), "LShapedCorridor")

	var notch := ManualDoorModeGrid2D.new([F.door(1,1,0,1)])
	var ends := ManualDoorModeGrid2D.new([F.door(0,0,1,0), F.door(0,2,1,2)])
	space = factory.get_configuration_space_over_corridor(elbow, notch, room, simple, PolygonGrid2D.get_square(2), ends)
	check.call(space != null and space.lines.is_empty(), "The far endpoint must clear the corridor")
	var single := ManualDoorModeGrid2D.new([F.door(0,0,0,0)])
	var pins := SimpleDoorModeGrid2D.new(0, 0)
	space = factory.get_configuration_space_over_corridor(room, pins, room, pins, PolygonGrid2D.get_square(2), single)
	check.call(space != null and space.lines.is_empty(), "Two orientations of one corner cannot connect both ends")

# Edgar.Aot DirectedConfigurationSpacesGeneratorTests
func test_directed(check: Callable) -> void:
	var room := PolygonGrid2D.get_square(5)
	var mode := ManualDoorModeGrid2D.new([F.door(5,2,5,3,DoorType.EXIT), F.door(0,2,0,3,DoorType.ENTRANCE),
		F.door(2,5,3,5), F.door(2,0,3,0,DoorType.ENTRANCE)])
	var space := factory.get_configuration_space(room, mode, room, mode)
	check.call(_matches(space, [[5,0,5,0], [0,5,0,5]]), "FromFixedToMoving")
	space = factory.get_configuration_space(room, mode, room, mode, ConfigurationSpaceDirection.FROM_MOVING_TO_FIXED)
	check.call(_matches(space, [[-5,0,-5,0], [0,-5,0,-5]]), "FromMovingToFixed")
	var hall := PolygonGrid2D.get_rectangle(3,1)
	for first in [DoorType.ENTRANCE, DoorType.EXIT]:
		var doors := ManualDoorModeGrid2D.new([F.door(0,0,0,1,first), F.door(3,0,3,1,3-first)])
		space = factory.get_configuration_space_over_corridor(room, mode, room, mode, hall, doors)
		check.call(_matches(space, [[8,0,8,0]] if first == DoorType.ENTRANCE else []), "OneWayCorridor %d" % first)
	var both := ManualDoorModeGrid2D.new([F.door(2,5,3,5), F.door(2,0,3,0)])
	var vertical := ManualDoorModeGrid2D.new([F.door(0,0,1,0), F.door(0,3,1,3)])
	space = factory.get_configuration_space_over_corridor(room, both, room, both, PolygonGrid2D.get_rectangle(1,3), vertical)
	check.call(_matches(space, [[0,8,0,8], [0,-8,0,-8]]), "AnyDirectionCorridor")
