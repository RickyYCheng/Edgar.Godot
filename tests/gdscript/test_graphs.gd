extends RefCounted

const BagOfEdgesGraph := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/bag_of_edges_graph.gd")
const BipartiteCheck := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/bipartite_check.gd")
const BreadthFirstChainDecomposition := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/breadth_first_chain_decomposition.gd")
const EdgarChain := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/chain.gd")
const GraphAlgorithms := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/graph_algorithms.gd")
const GraphUtils := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/graph_utils.gd")
const HopcroftKarp := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/hopcroft_karp.gd")
const IntGraph := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/int_graph.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const RoomDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_description_grid_2d.gd")
const UndirectedAdjacencyListGraph := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/graphs/undirected_adjacency_list_graph.gd")

const F := preload("fixtures.gd")

func _graph(size: int, edges: Array = []) -> UndirectedAdjacencyListGraph:
	var result := UndirectedAdjacencyListGraph.new()
	for i in size:
		result.add_vertex(i)
	for pair: Array in edges:
		result.add_edge(pair[0], pair[1])
	return result

func _sorted(nodes: Array) -> Array:
	var result := nodes.duplicate()
	result.sort()
	return result

func test_aliases(check: Callable) -> void:
	var graph := UndirectedAdjacencyListGraph.new()
	check.call(graph.add_vertices_range(10,10) and graph.vertices == range(10,20) and not graph.add_vertex(10), "AddVerticesRange")
	graph.add_edge(15,16)
	var aliases := IntGraph.new(graph)
	check.call(aliases.vertices == range(10) and aliases.vertices.map(aliases.get_original_vertex) == graph.vertices, "IntGraph vertex roundtrip")
	check.call(not aliases.add_vertex(10) and not aliases.add_edge(0,1) and not aliases.add_edge(16,15), "IntGraph rejects invalid edges")
	check.call(aliases.has_edge(aliases.get_vertex_alias(15),aliases.get_vertex_alias(16)) and aliases.has_edge(6,5), "IntGraph HasEdge")
	var directed := BagOfEdgesGraph.new()
	directed.add_vertex("From")
	directed.add_vertex("To")
	directed.add_edge("From","To")
	var mapped := IntGraph.new(directed)
	check.call(mapped.has_edge(0,1) and not mapped.has_edge(1,0) and mapped.get_neighbors(1) == [0], "Directed aliases")

# Edgar.Aot Edgar.Tests/Graphs/ShortestPathTests
func test_shortest(check: Callable) -> void:
	check.call(GraphAlgorithms.get_shortest_path(_graph(1), 0, 0) == [0], "OneNodePath")
	var path := _graph(4, [[0,1],[1,2],[2,3]])
	check.call(GraphAlgorithms.get_shortest_path(path,0,3) == [0,1,2,3], "SimplePath")
	var cycle := _graph(20)
	for i in 20:
		cycle.add_edge(i, (i + 1) % 20)
	check.call(GraphAlgorithms.get_shortest_path(cycle,10,14) == [10,11,12,13,14], "CycleWithShortAndLongPaths")
	check.call(GraphAlgorithms.get_shortest_path(cycle,[6,10],14) == [10,11,12,13,14], "MultipleStartingNodes")
	var edges := [[0,1],[1,2],[2,3],[3,4],[2,5],[5,6]]
	var tree := _graph(7, edges)
	check.call(_sorted(GraphAlgorithms.get_shortest_multi_path(tree,[0,4,6])) == range(7), "MultiPath_Simple")
	var detour := _graph(11, edges + [[4,7],[7,8],[8,9],[9,10],[10,6]])
	check.call(_sorted(GraphAlgorithms.get_shortest_multi_path(detour,[0,4,6])) == range(7), "MultiPath_SlightlyHarder")
	var shortcut := _graph(8, edges + [[5,7],[4,7]])
	check.call(_sorted(GraphAlgorithms.get_shortest_multi_path(shortcut,[0,4,7])) == [0,1,2,3,4,7], "MultiPath_Shortcut")
	var long_path := _graph(10)
	for i in 9:
		long_path.add_edge(i, i + 1)
	check.call(GraphAlgorithms.order_nodes_by_dfs_distance(long_path,[4],[4,5,6,7]) == [4,5,6,7], "OrderNodesByDFSDistance_Path")
	check.call(GraphAlgorithms.find_bridges(detour).size() == 2 and GraphAlgorithms.find_bridges(tree).size() == 6, "FindBridges")

# Edgar.GeneralAlgorithmsTests/Algorithms/Graphs
func test_planar(check: Callable) -> void:
	var utils := GraphUtils.new()
	check.call(GraphUtils.is_graph_connected(_graph(0)) and utils.is_planar(_graph(0)), "Empty")
	var graph := _graph(3, [[0,1],[1,2],[2,0]])
	var faces := utils.get_planar_faces(graph)
	check.call(GraphUtils.is_graph_connected(graph) and faces.size() == 2 and _sorted(faces[0]) == range(3) and _sorted(faces[1]) == range(3), "C3 faces")
	graph.add_vertex(3)
	graph.add_vertex(4)
	graph.add_edge(1,3)
	graph.add_edge(3,4)
	graph.add_edge(4,1)
	faces = utils.get_planar_faces(graph)
	var sets: Array = faces.map(_sorted)
	check.call(sets.size() == 3 and sets.has([0,1,2]) and sets.has([1,3,4]) and sets.has(range(5)), "Two triangles with articulation")
	var separate := _graph(6, [[0,1],[1,2],[2,0],[3,4],[4,5],[5,3]])
	check.call(not GraphUtils.is_graph_connected(separate) and not GraphUtils.is_graph_connected(_graph(2)), "Disconnected graphs")
	separate.add_edge(0,3)
	check.call(GraphUtils.is_graph_connected(separate), "Two connected cycles")
	var complete := _graph(5)
	for i in 5:
		for j in i:
			complete.add_edge(i,j)
	check.call(not utils.is_planar(complete) and not utils.error.is_empty(), "K5")
	var bipartite := _graph(6)
	for i in 3:
		for j in 3:
			bipartite.add_edge(i,j+3)
	check.call(not utils.is_planar(bipartite), "K3,3")
	var k4 := GraphAlgorithms.get_induced_subgraph(complete,range(4))
	faces = utils.get_planar_faces(k4)
	check.call(faces.size() == 4 and faces.all(func(face: Array) -> bool: return face.size() == 3), "K4 embedding")
	var grid := _graph(16)
	for i in 16:
		if i % 4:
			grid.add_edge(i - 1,i)
		if i >= 4:
			grid.add_edge(i - 4,i)
	faces = utils.get_planar_faces(grid)
	check.call(faces.size() == 10 and faces[-1].size() == 12, "Grid faces")
	var chains := BreadthFirstChainDecomposition.new().get_chains(grid)
	var nodes: Array = []
	for chain in chains:
		nodes.append_array(chain.nodes)
	check.call(chains.size() > 1 and _sorted(nodes) == range(16) and chains[0].is_from_face, "Grid chain coverage")

func test_matching(check: Callable) -> void:
	var star := _graph(4, [[0,1],[0,2],[0,3]])
	var eight := _graph(8, [[0,5],[0,6],[1,4],[2,5],[3,5],[3,7]])
	var complete := _graph(10)
	for i in 5:
		for j in 5:
			complete.add_edge(i,j+5)
	for case: Array in [[star,1], [eight,4], [complete,5]]:
		var graph: UndirectedAdjacencyListGraph = case[0]
		var matching := HopcroftKarp.new().get_maximum_matching(graph)
		var seen: Array = []
		var valid := true
		for edge in matching:
			valid = valid and graph.has_edge(edge.from, edge.to) and not seen.has(edge.from) and not seen.has(edge.to)
			seen.append_array([edge.from, edge.to])
		check.call(valid and matching.size() == case[1], "HopcroftKarp %d" % case[1])
	var bipartite := BipartiteCheck.new()
	check.call(bipartite.is_bipartite(complete) and bipartite.parts[0].size() == 5 and bipartite.parts[1].size() == 5, "Bipartite parts")
	check.call(not bipartite.is_bipartite(_graph(3, [[0,1],[1,2],[2,0]])), "Odd cycle")

# Edgar.Tests/Core/MapDescriptions/MapDescriptionTests
func test_level(check: Callable) -> void:
	var basic := RoomDescriptionGrid2D.new(false, [F.template(5,5)])
	var corridor := RoomDescriptionGrid2D.new(true, [F.hallway(2)])
	var level := LevelDescriptionGrid2D.new()
	level.add_room(0,basic)
	check.call(not level.add_room(0,corridor) and level.get_room_description(0) == basic, "DuplicateRoom")
	check.call(not level.add_connection(0,3), "Unknown endpoint")
	for i in range(1,4):
		level.add_room(i,basic)
		level.add_connection(0,i)
	check.call(not level.add_connection(0,1) and not level.add_connection(1,0), "DuplicatePassage")
	for graph: UndirectedAdjacencyListGraph in [level.get_graph(), level.get_graph_without_corridors()]:
		check.call(graph.vertices_count == 4 and graph.edges.size() == 3 and graph.get_neighbors(0) == [1,2,3], "OnlyBasicRooms")
	level = LevelDescriptionGrid2D.new()
	level.add_room(0,basic)
	level.add_room(1,corridor)
	level.add_room(2,corridor)
	level.add_room(3,basic)
	for i in 3:
		level.add_connection(i,i+1)
	check.call(not level.get_graph() and not level.get_graph_without_corridors(), "TwoNeighboringCorridors")
	level = LevelDescriptionGrid2D.new()
	level.add_room(0,corridor)
	for i in range(1,4):
		level.add_room(i,basic)
		level.add_connection(0,i)
	check.call(not level.get_graph() and not level.get_graph_without_corridors(), "CorridorTooManyNeighbors")
	check.call(level.get_room_description(0) == corridor and level.get_room_description(1) == basic, "GetRoomDescription")

func test_grid_chain_order(check: Callable) -> void:
	var grids := [
		[[0,1],[1,2],[0,3],[1,4],[2,5],[3,4],[4,5],[3,6],[4,7],[5,8],[6,7],[7,8]],
		[[8,7],[7,6],[8,5],[7,4],[6,3],[4,5],[3,4],[2,5],[1,4],[0,3],[1,2],[0,1]],
	]
	var expected := [[[5,4,7,8],[3,6],[1,0],[2]], [[0,3,4,1],[5,2],[6,7],[8]]]
	for i in grids.size():
		var chains := BreadthFirstChainDecomposition.new().get_chains(_graph(9, grids[i]))
		check.call(chains.map(func(c: EdgarChain) -> Array: return c.nodes) == expected[i],
				"Grid chain order shared with C# and C++")

func test_deep_path(check: Callable) -> void:
	var graph := _graph(4097)
	for i in 4096:
		graph.add_edge(i, i + 1)
	var bridges := GraphAlgorithms.find_bridges(graph)
	check.call(bridges.size() == 4096 and bridges[0].from == 4095 and bridges[-1].from == 0,
			"Long paths keep DFS postorder without recursive calls")
	check.call(GraphUtils.is_graph_connected(graph), "Long path stays connected")
