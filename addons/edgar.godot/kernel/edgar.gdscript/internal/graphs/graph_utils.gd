extends RefCounted

const _EdgarEdge := preload("edge.gd")
const _GraphAlgorithms := preload("graph_algorithms.gd")
const _UndirectedAdjacencyListGraph := preload("undirected_adjacency_list_graph.gd")

var error := ""

static func is_graph_connected(graph: _UndirectedAdjacencyListGraph) -> bool:
	return not graph.is_directed and (not graph.vertices_count or \
		_GraphAlgorithms.order_nodes_by_dfs_distance(graph, [graph.vertices[0]]).size() == graph.vertices_count)

func is_planar(graph: _UndirectedAdjacencyListGraph) -> bool:
	get_planar_faces(graph)
	return error.is_empty()

func get_planar_faces(graph: _UndirectedAdjacencyListGraph) -> Array[Array]:
	error = ""
	if graph.is_directed:
		error = "Planarity requires an undirected graph."
		return []
	# Attach children to their parent block before processing their descendants.
	var blocks := _GraphAlgorithms.get_blocks(graph)
	blocks.reverse()
	var walks: Array[Array] = []
	for block in blocks:
		var faces: Array[Array] = []
		if block.size() == 1:
			faces.append([block[0].from, block[0].to])
		else:
			faces = _embed(block)
			if faces.is_empty():
				error = "Graph is not planar."
				return []
		var joint: Variant = block[-1].from
		var parent := _incident_face(walks, joint)
		if parent >= 0:
			# Splice a closed excursion at the articulation. For a bridge this
			# walks out and back, consuming both directed sides of the edge.
			var child: Array = faces.pop_at(_incident_face(faces, joint))
			var pivot := child.find(joint)
			var excursion := child.slice(pivot + 1) + child.slice(0, pivot + 1)
			var boundary := walks[parent]
			var at := boundary.find(joint) + 1
			walks[parent] = boundary.slice(0, at) + excursion + boundary.slice(at)
		walks.append_array(faces)

	# The public contract lists distinct vertices per face, in first-visit
	# order. Chain decomposition expects a largest such face at the end.
	var result: Array[Array] = []
	var largest := 0
	for walk in walks:
		var visited: Dictionary = {}
		for node: Variant in walk:
			visited[node] = true
		result.append(visited.keys())
		if visited.size() > result[largest].size():
			largest = result.size() - 1
	if not result.is_empty():
		result.append(result.pop_at(largest))
	return result

func _incident_face(walks: Array[Array], joint: Variant) -> int:
	var selected := -1
	for i in walks.size():
		if walks[i].has(joint) and (selected < 0 or walks[i].size() > walks[selected].size()):
			selected = i
	return selected

## Incremental planar embedding of a biconnected block. Each unembedded
## component (or chord) must fit on a face containing all its attachments.
func _embed(edges: Array) -> Array[Array]:
	var remaining := _UndirectedAdjacencyListGraph.new()
	for edge: _EdgarEdge in edges:
		remaining.add_vertex(edge.from)
		remaining.add_vertex(edge.to)
		if edge != edges[0]:
			remaining.add_edge(edge.from, edge.to)
	var cycle := _GraphAlgorithms.get_shortest_path(remaining, edges[0].from, edges[0].to)
	var faces: Array[Array] = [cycle, cycle.duplicate()]
	faces[1].reverse()
	var used: Dictionary = {}
	var placed: Dictionary = {}
	_mark_path(cycle, placed, used)
	while used.size() < remaining.edges.size() * 2:
		var segments: Array[Array] = []
		var seen: Dictionary = {}
		for node: Variant in remaining.vertices:
			if placed.has(node) or seen.has(node):
				continue
			var queue := [node]
			seen[node] = true
			var ends: Array = []
			var i := 0
			while i < queue.size():
				for neighbor: Variant in remaining.get_neighbors(queue[i]):
					if placed.has(neighbor):
						if not ends.has(neighbor):
							ends.append(neighbor)
					elif not seen.has(neighbor):
						seen[neighbor] = true
						queue.append(neighbor)
				i += 1
			segments.append([ends, queue])
		for edge in remaining.edges:
			if placed.has(edge.from) and placed.has(edge.to) and not used.has([edge.from, edge.to]):
				segments.append([[edge.from, edge.to], []])
		var fewest := faces.size() + 1
		var selected: Array = []
		var target := -1
		for segment in segments:
			var choices: Array[int] = []
			for i in faces.size():
				if segment[0].all(func(key: Variant) -> bool: return faces[i].has(key)):
					choices.append(i)
			if choices.is_empty():
				return []
			if choices.size() < fewest:
				selected = segment
				target = choices[0]
				fewest = choices.size()
		if target < 0 or selected[0].size() < 2:
			return []
		var path: Array = selected[0].slice(0, 2)
		if not selected[1].is_empty():
			var sub := _GraphAlgorithms.get_induced_subgraph(remaining, selected[1])
			var starts: Array = []
			for neighbor: Variant in remaining.get_neighbors(path[0]):
				if sub.has_vertex(neighbor):
					starts.append(neighbor)
			for last: Variant in remaining.get_neighbors(path[1]):
				if sub.has_vertex(last):
					path = [path[0]] + _GraphAlgorithms.get_shortest_path(sub, starts, last) + [path[1]]
					break
		_mark_path(path, placed, used)
		var face := faces[target]
		var a := face.find(path.front())
		var b := face.find(path.back())
		if a > b:
			path.reverse()
			a = face.find(path.front())
			b = face.find(path.back())
		faces[target] = path + face.slice(b + 1) + face.slice(0, a)
		path.reverse()
		faces.append(path + face.slice(a + 1, b))
	return faces

func _mark_path(path: Array, placed: Dictionary, used: Dictionary) -> void:
	for i in path.size():
		placed[path[i]] = true
		if i:
			used[[path[i - 1], path[i]]] = true
			used[[path[i], path[i - 1]]] = true
