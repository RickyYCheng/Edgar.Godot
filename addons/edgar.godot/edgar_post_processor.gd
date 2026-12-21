# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

func _post_process(base_node: Node2D):
	var tile_size := Vector2.ONE
	for node in base_node.get_children():
		if node is TileMapLayer:
			tile_size = Vector2(node.tile_set.tile_size)
	
	var lnk : Node2D = base_node.get_children().filter(func(node): return node.name == "lnk")[0]

	var boundary : PackedVector2Array
	var doors : Array[PackedVector2Array]
	
	var nodes := lnk.get_children()
	var anchor_nodes := nodes.filter(func(node): return node.name == "Anchor" or (node.has_meta("lnk") and node.get_meta("lnk") == "anchor"))
	var bound_nodes := nodes.filter(func(node): return node.name == "Boundary" or (node.has_meta("lnk") and node.get_meta("lnk") == "boundary"))
	var door_nodes := nodes.filter(func(node): return node.has_meta("lnk") and node.get_meta("lnk") == "door")
	
	var anchor_node = anchor_nodes[0] if not anchor_nodes.is_empty() else null
	var bound_node = bound_nodes[0] # NOTE: must have a boundary node
	
	boundary = bound_node.polygon
	var i := 0
	while i < boundary.size():
		boundary[i] += bound_node.position
		boundary[i] /= tile_size
		i += 1
	
	for node in door_nodes:
		var door : PackedVector2Array = node.points
		var j := 0
		while j < door.size():
			door[j] += node.position
			door[j] /= tile_size
			j += 1
		doors.push_back(door)
	
	var transformations : PackedInt32Array
	if lnk.has_meta("transformations"):
		var str = lnk.get_meta("transformations")
		var obj := JSON.parse_string(str)
		transformations = obj
	else:
		transformations = [0]
	
	var lnk_dict := {
		"boundary": boundary,
		"doors": doors,
		"transformations": transformations,
	}
	
	var anchor = anchor_node.global_position / tile_size if anchor_node else Vector2.ZERO
	
	base_node.set_meta("lnk", lnk_dict)
	base_node.set_meta("anchor", anchor)
	base_node.set_meta("tile_size", tile_size)
	
	base_node.remove_child(lnk)
	lnk.queue_free()
	
	return base_node
