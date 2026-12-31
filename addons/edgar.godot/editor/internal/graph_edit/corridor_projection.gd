# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

## A collapsed connection stands for exactly two edges of the undirected graph.
## Keep the real endpoints and edge order out of GraphEdit's connection cache.
var corridors: Dictionary[String, Dictionary] = {}
var folded: Dictionary[String, Dictionary] = {}
var edges: Array[Dictionary] = []


func _init(nodes: Dictionary, source: Array, expanded: Dictionary) -> void:
	corridors = collapsible_paths(nodes, source)
	for key in corridors:
		if not expanded.has(key):
			folded[key] = _orient(corridors[key], nodes[key])

	for edge in source:
		if not folded.has(edge.from_node) and not folded.has(edge.to_node):
			edges.append(_orient(edge, edge))
	edges.append_array(folded.values())


# Recheck the same topology when applying a previously displayed command.
static func collapsible_paths(nodes: Dictionary, source: Array) -> Dictionary[String, Dictionary]:
	var paths: Dictionary[String, Dictionary] = {}
	var incident := {}
	var occupied := {}
	for key in nodes:
		if nodes[key].get("is_corridor_room", false):
			incident[key] = []
	for edge in source:
		var a: String = edge.from_node
		var b: String = edge.to_node
		if incident.has(a):
			incident[a].append(edge)
		if incident.has(b):
			incident[b].append(edge)
		occupied[_pair(a, b)] = true

	# GraphEdit can only draw a single wire between the same two ports.
	# Reserve both directions before folding any of the parallel paths.
	var candidates := {}
	for key: String in incident:
		var links: Array = incident[key]
		if links.size() != 2:
			continue
		var first: Dictionary = links[0]
		var second: Dictionary = links[1]
		var a: String = first.from_node if first.to_node == key else first.to_node
		var b: String = second.to_node if second.from_node == key else second.from_node
		if a == b or incident.has(a) or incident.has(b) or not nodes.has(a) or not nodes.has(b):
			continue
		var pair := _pair(a, b)
		if candidates.has(pair):
			occupied[pair] = true
		# Respect A -> H -> B even if H -> B occurs first in the file.
		if first.from_node == key and second.to_node == key:
			candidates[pair] = {"from_node": b, "to_node": a, "via": key}
		else:
			candidates[pair] = {"from_node": a, "to_node": b, "via": key}
	for pair in candidates:
		if occupied.has(pair):
			continue
		var path: Dictionary = candidates[pair]
		paths[path.via] = path
	return paths


# The saved editor preference applies to the drawing only. A folded path
# and its two expanded segments can use different sides of the same rooms.
static func _orient(path: Dictionary, owner: Dictionary) -> Dictionary:
	if owner.get("editor_flipped", false):
		return path.merged({"from_node": path.to_node, "to_node": path.from_node}, true)
	return path


static func _pair(a: String, b: String) -> Array:
	return [a, b] if a < b else [b, a]


func between(a: String, b: String) -> String:
	for key in corridors:
		var path := corridors[key]
		if (path.from_node == a and path.to_node == b) or (path.from_node == b and path.to_node == a):
			return key
	return ""
