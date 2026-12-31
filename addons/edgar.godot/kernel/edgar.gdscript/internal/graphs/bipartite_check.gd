extends RefCounted

const _UndirectedAdjacencyListGraph := preload("undirected_adjacency_list_graph.gd")

var parts: Array[Array] = []

func is_bipartite(graph: _UndirectedAdjacencyListGraph) -> bool:
	parts = [[], []]
	var color: Dictionary[Variant, int] = {}
	for root: Variant in graph.vertices:
		if color.has(root):
			continue
		var queue := [root]
		color[root] = 0
		var i := 0
		while i < queue.size():
			var node: Variant = queue[i]
			i += 1
			parts[color[node]].append(node)
			for neighbor: Variant in graph.get_neighbors(node):
				if not color.has(neighbor):
					color[neighbor] = 1 - color[node]
					queue.append(neighbor)
				elif color[neighbor] == color[node]:
					parts.clear()
					return false
	return true
