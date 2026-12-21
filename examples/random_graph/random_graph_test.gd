# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends EdgarRenderer2D
## Build a different connected graph for the injected seed, then let the
## ordinary renderer solve the geometry. The source graph stays unmodified.

const VAULT := preload("../dungeon/vault.edgar-graph")


func generate_layout() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var pool := ["Gallery", "Forge", "Crypt", "Library", "Shrine"]
	var ids: Array[String] = []
	for i in random.randi_range(3, 5):
		ids.append(pool.pop_at(random.randi_range(0, pool.size() - 1)))
	var links := [["Entry", ids[0]], [ids[0], ids[1]], [ids[1], ids[2]], [ids[2], "Vault"]]
	if ids.size() >= 4:
		links.append([ids[0], ids[3]])
		if random.randi_range(0, 1):
			links.append([ids[3], ids[2]])
	if ids.size() == 5:
		links.append([ids[2], ids[4]])
	var templates: Dictionary = VAULT.get_meta("nodes")
	var nodes := {}
	var edges := []
	for i in links.size():
		var hall := "Hall %d" % (i + 1)
		var a: String = links[i][0]
		var b: String = links[i][1]
		for id in [a, hall, b]:
			nodes[id] = templates[id].duplicate()
		edges.append({"from_node": a, "to_node": hall})
		edges.append({"from_node": hall, "to_node": b})
	var generated := VAULT.duplicate(true) as EdgarGraphResource
	generated.set_meta("nodes", nodes)
	generated.set_meta("edges", edges)
	level = generated
	super()
