# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Convert YATI's marker nodes to the same cell coordinates used by the
## metadata reader. Leave incomplete rooms intact so the renderer can reject
## the template before it clears any of the destination layers.


func _post_process(base_node: Node2D) -> Node2D:
	if not base_node:
		return null
	var lnk := base_node.get_node_or_null("lnk") as Node2D
	if not lnk:
		return base_node
	var tile_size := Vector2.ONE
	for layer in base_node.get_children():
		if layer is TileMapLayer and layer.tile_set:
			tile_size = Vector2(layer.tile_set.tile_size)
			break
	if tile_size.x <= 0 or tile_size.y <= 0:
		return base_node
	var boundary := PackedVector2Array()
	var doors: Array[PackedVector2Array] = []
	var anchor := Vector2.ZERO
	for node in lnk.get_children():
		var role: Variant = node.get_meta("lnk", "")
		if not (role is String or role is StringName):
			return base_node
		if node.name == &"Anchor" or role == "anchor":
			if node is Node2D:
				anchor = node.global_position / tile_size
		elif node.name == &"Boundary" or role == "boundary":
			if not node is Polygon2D or node.polygon.size() < 4:
				return base_node
			boundary = _cells(node.polygon, node.position, tile_size)
		elif role == "door":
			if not node is Line2D or node.points.size() < 2:
				return base_node
			doors.append(_cells(node.points, node.position, tile_size))
	var operations := parse_transformations(lnk.get_meta("transformations", ""))
	if boundary.is_empty() or operations.is_empty():
		return base_node
	base_node.set_meta("lnk", {
		"boundary": boundary,
		"doors": doors,
		"transformations": operations,
	})
	base_node.set_meta("anchor", anchor)
	base_node.set_meta("tile_size", tile_size)
	base_node.remove_child(lnk)
	lnk.queue_free()
	return base_node


static func _cells(points: PackedVector2Array, origin: Vector2, tile_size: Vector2) -> PackedVector2Array:
	return Transform2D(0.0, origin).scaled(Vector2.ONE / tile_size) * points


static func parse_transformations(value: Variant) -> PackedInt32Array:
	if value is String:
		if value.is_empty():
			return PackedInt32Array([0])
		value = JSON.parse_string(value)
	if not (value is Array or value is PackedInt32Array or value is PackedInt64Array):
		return PackedInt32Array()
	for operation in value:
		if not (operation is int or operation is float) or operation < 0 or operation > 7 \
				or operation != int(operation):
			return PackedInt32Array()
	return PackedInt32Array(value)
