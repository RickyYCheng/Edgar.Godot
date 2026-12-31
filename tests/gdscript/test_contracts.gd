extends RefCounted

const FixedConfigurationConstraint := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/fixed_configuration_constraint.gd")
const GraphAlgorithms := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/graph_algorithms.gd")
const GraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/graph_based_generator_grid_2d.gd")
const GraphUtils := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/graph_utils.gd")
const LayoutDoorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_door_grid_2d.gd")
const LayoutGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_grid_2d.gd")
const LayoutRoomGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_room_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const OrthogonalLineGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/orthogonal_line_grid_2d.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const PolygonOverlap := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_overlap.gd")
const RecursiveGraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/recursive_graph_based_generator_grid_2d.gd")
const RoomDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_description_grid_2d.gd")
const SimulatedAnnealingEventArgs := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/simulated_annealing_event_args.gd")
const UndirectedAdjacencyListGraph := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/undirected_adjacency_list_graph.gd")

const F := preload("fixtures.gd")
const Oracle := preload("layout_oracle.gd")

func test_02_node_filters(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 4)
	for i in 3:
		graph.add_edge(i, i + 1)
	var starts := [0, 3]
	var empty: Array[int] = []
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, [0]) == [0,1,2,3], "omitted filter")
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, [0], null) == [0,1,2,3], "null filter")
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, [0], []) == [0], "explicit empty filter")
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, starts, empty) == [0,3], "retain all starts")
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, starts, [1]) == [0,3,1], "subset excludes starts")
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(graph, [0], [2,3]) == [0], "cannot traverse excluded nodes")

func _clique(graph: UndirectedAdjacencyListGraph, vertices: Array) -> void:
	for i in vertices.size():
		for j in range(i + 1, vertices.size()):
			graph.add_edge(vertices[i], vertices[j])

# Each K4 must still have its four triangular faces after projecting away
# adjacent blocks. A bridge belongs to a single face, incident to both ends.
func _triangles(faces: Array[Array], vertices: Array) -> bool:
	var missing: Array = []
	for skipped: Variant in vertices:
		var triangle := vertices.duplicate()
		triangle.erase(skipped)
		triangle.sort()
		missing.append(triangle)
	for face in faces:
		var local := face.filter(vertices.has)
		if local.size() <= 1:
			continue
		local.sort()
		if not missing.has(local):
			return false
		missing.erase(local)
	return missing.is_empty()

func test_03_pendant_each_vertex(check: Callable) -> void:
	for attachment in 4:
		var graph := UndirectedAdjacencyListGraph.new()
		graph.add_vertices_range(0, 5)
		_clique(graph, range(4))
		graph.add_edge(attachment, 4)
		var faces := GraphUtils.new().get_planar_faces(graph)
		var sizes: Array[int] = []
		for face in faces:
			sizes.append(face.size())
		sizes.sort()
		check.call(sizes == [3,3,3,4] and _triangles(faces, range(4)) and faces[-1].has(4)
			and faces[-1].has(attachment), "K4 leaf at %d: %s" % [attachment, faces])

func test_03_articulation(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 7)
	_clique(graph, [0,1,2,3])
	_clique(graph, [0,4,5,6])
	var faces := GraphUtils.new().get_planar_faces(graph)
	check.call(faces.size() == 7 and _triangles(faces, [0,1,2,3]) and _triangles(faces, [0,4,5,6]),
		"two tetrahedra share a single cut vertex: %s" % [faces])
	check.call(faces[-1].size() == 5 and faces[-1].count(0) == 1, "articulation appears once in merged face")

func test_03_bridge_path(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 9)
	_clique(graph, [0,1,2,3])
	graph.add_edge(0,4)
	graph.add_edge(4,5)
	_clique(graph, [5,6,7,8])
	var faces := GraphUtils.new().get_planar_faces(graph)
	check.call(faces.size() == 7 and _triangles(faces, [0,1,2,3]) and _triangles(faces, [5,6,7,8]),
		"bridge path between two tetrahedra: %s" % [faces])
	var outer := faces[-1]
	check.call(outer.size() == 7 and outer.has(0) and outer.has(5) and outer.count(4) == 1
		and faces.filter(func(face: Array) -> bool: return face.has(4)).size() == 1, "bridge path is on one boundary")

func test_03_several_attachments(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 8)
	_clique(graph, range(4))
	for i in 4:
		graph.add_edge(i, i + 4)
	var faces := GraphUtils.new().get_planar_faces(graph)
	check.call(faces.size() == 4 and _triangles(faces, range(4)), "no face can include all four anchors")
	for i in 4:
		var incident := faces.filter(func(face: Array) -> bool: return face.has(i + 4))
		check.call(incident.size() == 1 and incident[0].count(i + 4) == 1 and incident[0].count(i) == 1,
			"bridge %d-%d attached at the right corner" % [i, i + 4])

func test_03_first_visit_order(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 6)
	for i in 4:
		graph.add_edge(i, (i + 1) % 4)
	graph.add_edge(2,4)
	graph.add_edge(4,5)
	var faces := GraphUtils.new().get_planar_faces(graph)
	var outer := faces[-1]
	var at := outer.find(2)
	var rotated := outer.slice(at) + outer.slice(0, at)
	check.call(faces.size() == 2 and (rotated == [2,4,5,1,0,3] or rotated == [2,4,5,3,0,1]),
		"visit bridge subtree at its articulation: %s" % [outer])

func test_03_disconnected_walks(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	graph.add_vertices_range(0, 7)
	_clique(graph, [0,1,2])
	_clique(graph, [3,4,5])
	var faces := GraphUtils.new().get_planar_faces(graph)
	for face in faces:
		face.sort()
	check.call(faces.size() == 4 and faces.count([0,1,2]) == 2 and faces.count([3,4,5]) == 2,
		"components without a shared vertex cannot share a traversal")

func test_04_shrink_end(check: Callable) -> void:
	for step: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
		var line := OrthogonalLineGrid2D.new(Vector2i.ZERO, step * 3)
		var expanded := line.shrink(0,-1)
		check.call(expanded.from == Vector2i.ZERO and expanded.to == step * 4
			and expanded.get_direction() == line.get_direction(), "negative end trim %s" % step)
		var symmetric := line.shrink(-1)
		check.call(symmetric.from == -step and symmetric.to == step * 4, "symmetric extension %s" % step)
		var point := line.shrink(4,-1)
		check.call(point.from == step * 4 and point.length == 0 and point.shrink(-1,0).from == step * 3
			and not line.shrink(5,-1), "degenerate limit %s" % step)

func test_05_touch_length(check: Callable) -> void:
	var square := PolygonGrid2D.get_square(3)
	for y in [0, 3, 4]:
		var delta := Vector2i(3, y)
		check.call(not PolygonOverlap.do_touch(square, Vector2i.ZERO, square, delta, -1)
			and not PolygonOverlap.do_touch(square, delta, square, Vector2i.ZERO, -5), "reject negative length at y=%d" % y)
		check.call(PolygonOverlap.do_touch(square, Vector2i.ZERO, square, delta, 0) == (y <= 3), "zero length at y=%d" % y)

func _pair() -> LevelDescriptionGrid2D:
	var level := LevelDescriptionGrid2D.new()
	var description := RoomDescriptionGrid2D.new(false, [F.template(3,3)])
	level.add_room(0, description)
	level.add_room(1, description)
	level.add_connection(0,1)
	return level

func _recursive(level: LevelDescriptionGrid2D) -> RecursiveGraphBasedGeneratorGrid2D:
	var generator := RecursiveGraphBasedGeneratorGrid2D.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	generator.inject_random_generator(rng)
	generator.configuration.early_stop_if_iterations_exceeded = 35
	return generator

func _trace(generator: GraphBasedGeneratorGrid2D) -> Array[String]:
	var events: Array[String] = []
	generator.on_perturbed.connect(func(layout: LayoutGrid2D) -> void: events.append("p%d" % layout.rooms.size()))
	generator.on_partial_valid.connect(func(_layout: LayoutGrid2D) -> void: events.append("partial"))
	generator.on_simulated_annealing_event.connect(func(e: SimulatedAnnealingEventArgs) -> void: events.append(e.description))
	generator.on_valid.connect(func(layout: LayoutGrid2D) -> void: events.append("v%d" % layout.rooms.size()))
	return events

func test_07_mutating_listener(check: Callable) -> void:
	var level := _pair()
	var generator := F.generator(level)
	var events := _trace(generator)
	var snapshots: Array[LayoutGrid2D] = []
	var rooms: Array[LayoutRoomGrid2D] = []
	var doors: Array[LayoutDoorGrid2D] = []
	generator.on_valid.connect(func(layout: LayoutGrid2D) -> void:
		snapshots.append(layout)
		var room := layout.rooms[0]
		rooms.append(room)
		var door := room.doors[0]
		doors.append(door)
		room.position = Vector2i(-200, 300)
		room.outline.bounding_rectangle.b = Vector2i.ZERO
		door.door_line.from = Vector2i.ONE
		door.to_room = null
		room.doors.clear()
		layout.rooms.clear())
	var first := generator.generate_layout()
	check.call(Oracle.valid(level, first) and snapshots.size() == 1 and snapshots[0] != first
		and snapshots[0].rooms.is_empty(), "mutating on_valid must not change returned layout")
	if not first or first.rooms.is_empty():
		return
	var room := first.rooms[0]
	check.call(room != rooms[0] and room.outline != rooms[0].outline and room.outline.bounding_rectangle.b == Vector2i(3,3)
		and room.doors[0] != doors[0] and room.doors[0].door_line != doors[0].door_line, "owned nested objects")
	var signature := Oracle.signature(first)
	var second := generator.generate_layout()
	check.call(Oracle.valid(level, second) and second != first and Oracle.signature(first) == signature
		and snapshots.size() == 2 and snapshots[0] != snapshots[1], "subsequent generation has its own output")
	check.call(events == ["p2","p2","LayoutGenerated","v2","p2","p2","LayoutGenerated","v2"],
		"ordinary tree event order: %s" % [events])

func test_09_10_recursive_success(check: Callable) -> void:
	var level := _pair()
	level.clusters = [[0,1]]
	var generator := _recursive(level)
	var events := _trace(generator)
	var snapshots: Array[LayoutGrid2D] = []
	generator.on_valid.connect(func(snapshot: LayoutGrid2D) -> void: snapshots.append(snapshot))
	for i in 2:
		var result := generator.generate_layout()
		check.call(Oracle.valid(level, result) and snapshots.size() == i + 1 and snapshots[i] != result
			and Oracle.valid(level, snapshots[i]) and snapshots[i].rooms[0] != result.rooms[0], "recursive ownership %d" % i)
		check.call(events == ["p0","v2"] and generator.iterations_count == 1,
			"only outer perturbation and final event: %s" % [events])
		events.clear()

func test_09_10_recursive_cycle(check: Callable) -> void:
	var level := F.simple()
	level.clusters = [[0,1,2,3]]
	var ordinary := F.generator(level)
	var inner_events := _trace(ordinary)
	check.call(Oracle.valid(level, ordinary.generate_layout()) and inner_events.has("partial")
		and inner_events.has("LayoutGenerated"), "cycle exercises partial success and annealing")
	var recursive := _recursive(level)
	var outer_events := _trace(recursive)
	check.call(Oracle.valid(level, recursive.generate_layout()) and outer_events == ["p0","v4"],
		"cluster hides inner cycle events: %s" % [outer_events])

func test_09_10_recursive_cancel_and_reuse(check: Callable) -> void:
	var level := _pair()
	level.clusters = [[0,1]]
	var generator := _recursive(level)
	var events := _trace(generator)
	generator.configuration.early_stop_if_iterations_exceeded = -1
	generator.set_cancellation_token(func() -> bool: return not events.is_empty())
	check.call(not generator.generate_layout() and generator.error == "Cancelled." and events == ["p0"],
		"cancel after outer perturbation")
	events.clear()
	check.call(Oracle.valid(level, generator.generate_layout()) and events == ["p0","v2"], "cancelled generator reuse")

func test_09_10_recursive_backtracking(check: Callable) -> void:
	var level := _pair()
	level.clusters = [[0],[1]]
	# The boundary reserve can attach, but the next cluster's fixed room cannot.
	level.constraints.append(FixedConfigurationConstraint.new(1, level.get_room_description(1).room_templates[0], Vector2i(60,60)))
	var generator := _recursive(level)
	generator.configuration.early_stop_if_iterations_exceeded = 3
	var events := _trace(generator)
	check.call(not generator.generate_layout() and generator.error.contains("Iteration") and generator.iterations_count == 4
		and events == ["p0","p1","p0","p0"], "resume outer yield before retry: %s" % [events])
