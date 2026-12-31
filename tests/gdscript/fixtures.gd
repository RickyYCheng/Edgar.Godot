extends RefCounted

const DoorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_grid_2d.gd")
const DoorType := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_type.gd")
const GraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/graph_based_generator_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const ManualDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/manual_door_mode_grid_2d.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const PolygonGrid2DBuilder := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d_builder.gd")
const RoomDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_description_grid_2d.gd")
const RoomTemplateGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_template_grid_2d.gd")
const SimpleDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/simple_door_mode_grid_2d.gd")
const TransformationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/transformation_grid_2d.gd")

static func door(x1: int, y1: int, x2: int, y2: int, type: int = DoorType.UNDIRECTED) -> DoorGrid2D:
	return DoorGrid2D.new(Vector2i(x1, y1), Vector2i(x2, y2), null, type)

static func hallway(width: int) -> RoomTemplateGrid2D:
	return RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(width, 1),
		ManualDoorModeGrid2D.new([door(0, 0, 0, 1), door(width, 0, width, 1)]), "Hall", -1, [0, 1])

static func template(width: int, height: int, operations: Array[int] = [0]) -> RoomTemplateGrid2D:
	return RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(width, height), SimpleDoorModeGrid2D.new(1, 1), "Room", -1, operations)

static func simple() -> LevelDescriptionGrid2D:
	var description := RoomDescriptionGrid2D.new(false, [template(8, 8), template(6, 10)])
	var level := LevelDescriptionGrid2D.new()
	for i in 4:
		level.add_room(i, description)
	for edge: Array in [[0, 1], [0, 3], [1, 2], [2, 3]]:
		level.add_connection(edge[0], edge[1])
	return level

static func basics() -> LevelDescriptionGrid2D:
	var description := RoomDescriptionGrid2D.new(false, [template(6,10,[0,1]), template(8,8)])
	var level := LevelDescriptionGrid2D.new()
	for i in 5:
		level.add_room(i,description)
	for edge: Array in [[0,1],[0,3],[0,4],[1,2],[2,3]]:
		level.add_connection(edge[0],edge[1])
	return level

static func corridors() -> LevelDescriptionGrid2D:
	var basic := RoomDescriptionGrid2D.new(false, [template(8, 8, [0, 1]), template(6, 6, [0, 1]), template(6, 10, [0, 1])])
	var hall := RoomDescriptionGrid2D.new(true, [hallway(2), hallway(4)])
	var level := LevelDescriptionGrid2D.new()
	for i in 13:
		level.add_room(i, basic)
	var index := 13
	for edge: Array in [[0, 1], [0, 2], [0, 8], [1, 3], [1, 4], [1, 5], [2, 6], [2, 7],
			[5, 9], [6, 9], [8, 10], [8, 11], [8, 12]]:
		level.add_room(index, hall)
		level.add_connection(edge[0], index)
		level.add_connection(edge[1], index)
		index += 1
	return level

static func generator(level: LevelDescriptionGrid2D, value: int = 12) -> GraphBasedGeneratorGrid2D:
	var result := GraphBasedGeneratorGrid2D.new(level)
	result.configuration.early_stop_if_iterations_exceeded = 3000
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	result.inject_random_generator(rng)
	return result

static func _shape(points: Array[int]) -> PolygonGrid2D:
	var builder := PolygonGrid2DBuilder.new()
	for i in range(0, points.size(), 2):
		builder.add_point(points[i], points[i + 1])
	return builder.build()

# Edgar.Examples/ComplexDungeonExample: distinct templates, including the two
# identical outlines assigned to different roles. String IDs stand in for Room.
static func complex_dungeon() -> LevelDescriptionGrid2D:
	var rotations := TransformationGrid2D.get_rotations()
	var normal := SimpleDoorModeGrid2D.new(1,2)
	var large := SimpleDoorModeGrid2D.new(1,4)
	var n3 := _shape([-11,6,-5,6,-5,5,-3,5,-3,6,2,6,2,5,4,5,4,6,10,6,10,-1,4,-1,4,0,2,0,2,-1,-3,-1,-3,0,-5,0,-5,-1,-11,-1])
	var n4 := _shape([-39,1,-37,1,-37,10,-39,10,-39,15,-26,15,-26,10,-28,10,-28,1,-26,1,-26,-4,-39,-4])
	var n5 := _shape([-14,3,0,3,0,5,-14,5,-14,12,8,12,8,-4,-6,-4,-6,-6,8,-6,8,-13,-14,-13])
	var trimmed := _shape([-8,7,-7,7,-7,8,3,8,3,7,4,7,4,-3,3,-3,3,-4,-7,-4,-7,-3,-8,-3])
	var exit_doors := ManualDoorModeGrid2D.new([door(4,2,4,1), door(-3,2,-3,1), door(0,4,1,4), door(0,-1,1,-1)])
	var regular := RoomDescriptionGrid2D.new(false, [
		RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(15,19), normal, "Normal 1",-1,rotations),
		RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(13,15), normal, "Normal 2",-1,rotations),
		RoomTemplateGrid2D.new(n3, normal, "Normal 3",-1,rotations),
		RoomTemplateGrid2D.new(n4, normal, "Normal 4",-1,rotations),
		RoomTemplateGrid2D.new(n5, normal, "Normal 5"),
		RoomTemplateGrid2D.new(PolygonGrid2D.get_square(13), normal, "Normal 6"),
		RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(12,17), SimpleDoorModeGrid2D.new(1,3), "Normal 7",-1,rotations)])
	var reward := RoomTemplateGrid2D.new(trimmed, normal, "Reward")
	var roles: Dictionary[String, RoomTemplateGrid2D] = {
		"Spawn": RoomTemplateGrid2D.new(PolygonGrid2D.get_square(11), normal, "Spawn"),
		"Boss": RoomTemplateGrid2D.new(PolygonGrid2D.get_square(26), large, "Boss",-1,rotations),
		"Hub": RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(20,26), large, "Hub 1",-1,rotations),
		"Exit": RoomTemplateGrid2D.new(_shape([-3,4,4,4,4,-1,-3,-1]), exit_doors, "Exit"),
		"Shop": RoomTemplateGrid2D.new(trimmed, normal, "Shop"), "R1": reward, "R2": reward}
	var level := LevelDescriptionGrid2D.new()
	level.minimum_room_distance = 2
	var ids := ["Spawn","N1","N2","N3","N4","Boss","Exit","N5","Shop","N6","R1","Hub","R2","N7","N8"]
	for id: String in ids:
		level.add_room(id, RoomDescriptionGrid2D.new(false,[roles[id]]) if roles.has(id) else regular)
	var halls: Array[RoomTemplateGrid2D] = []
	for width: int in [4,6,8]:
		var doors := ManualDoorModeGrid2D.new([door(0,1,0,2), door(width,1,width,2)])
		halls.append(RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(width,3), doors, "Hall",-1,rotations))
	var corridor := RoomDescriptionGrid2D.new(true, halls)
	var index := 0
	for edge: Array in [[0,1],[1,2],[2,3],[3,4],[4,5],[5,6],[2,7],[7,8],[8,9],[9,10],[10,7],[3,11],[11,12],[12,13],[13,14],[14,11]]:
		var hall := "Hall%d" % index
		level.add_room(hall,corridor)
		level.add_connection(ids[edge[0]],hall)
		level.add_connection(ids[edge[1]],hall)
		index += 1
	return level
