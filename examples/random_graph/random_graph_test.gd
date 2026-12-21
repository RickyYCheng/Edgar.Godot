# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends EdgarRenderer2D
## graph_seed picks the rooms and their links. The renderer's own seed
## controls only the spatial solution of that graph.

const VAULT := preload("../dungeon/vault.edgar-graph")
const SPACING := 480

@export var graph_seed := 36

var links: Array[Array] = []
var _points: Dictionary[String, Vector2i] = {}
var _built_seed: int


func generate_layout() -> void:
	if links.is_empty() or _built_seed != graph_seed:
		_roll_links()
		level = _graph()
		_built_seed = graph_seed
	super()


func _roll_links() -> void:
	links = []
	_points.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = graph_seed
	var pool := ["Gallery", "Forge", "Crypt", "Library", "Shrine"]
	var rooms: Array[String] = []
	# Adjacent rolls always have different room counts, even when the
	# shuffled names happen to start in exactly the same order.
	for i in 5 - posmod(graph_seed, 3):
		rooms.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	var length := rng.randi_range(maxi(2, rooms.size() - 2), 3)
	var path := rooms.slice(0, length)
	var junctions := path.duplicate()
	path.push_front("Entry")
	path.append("Vault")
	for i in path.size():
		_points[path[i]] = Vector2i(i, 0)
		if i > 0:
			links.append([path[i - 1], path[i]])

	# Add dead ends or an alternate route. Keep at most three doors per
	# chamber and even cycles for the square room and hall templates.
	var side := -1 if rng.randi_range(0, 1) else 1
	for i in range(length, rooms.size()):
		if i == length and length == 3 and rng.randi_range(0, 1):
			links.append([path[1], rooms[i]])
			links.append([rooms[i], path[3]])
			_points[rooms[i]] = Vector2i(2, side)
			junctions = [path[2]]
		else:
			var from: String = junctions.pop_at(rng.randi_range(0, junctions.size() - 1))
			links.append([from, rooms[i]])
			_points[rooms[i]] = _points[from] + Vector2i(0, side)
		side *= -1


func _graph() -> EdgarGraphResource:
	var templates: Dictionary = VAULT.get_meta("nodes")
	var nodes := {}
	var edges := []
	for id in _points:
		nodes[id] = templates[id].duplicate()
		nodes[id].position_offset = _position(_points[id] * SPACING)
	for i in links.size():
		var hall := "Hall %d" % (i + 1)
		var a: String = links[i][0]
		var b: String = links[i][1]
		nodes[hall] = templates[hall].duplicate()
		nodes[hall].position_offset = _position((_points[a] + _points[b]) * SPACING / 2)
		edges.append({"from_node": a, "to_node": hall})
		edges.append({"from_node": hall, "to_node": b})
	var graph := VAULT.duplicate(true) as EdgarGraphResource
	graph.set_meta("nodes", nodes)
	graph.set_meta("edges", edges)
	return graph


func _position(point: Vector2i) -> Dictionary:
	return {"x": point.x, "y": point.y}
