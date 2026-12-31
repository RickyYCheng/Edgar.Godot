# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted

const _DoorGrid2D := preload("doors/door_grid_2d.gd")
const _GraphBasedGeneratorConfig := preload("solver/graph_based_generator_config.gd")
const _GraphBasedGeneratorGrid2D := preload("grid/graph_based_generator_grid_2d.gd")
const _LevelDescriptionGrid2D := preload("grid/level_description_grid_2d.gd")
const _ManualDoorModeGrid2D := preload("doors/manual_door_mode_grid_2d.gd")
const _PolygonGrid2D := preload("geometry/polygon_grid_2d.gd")
const _RoomDescriptionGrid2D := preload("grid/room_description_grid_2d.gd")
const _RoomTemplateGrid2D := preload("grid/room_template_grid_2d.gd")

# The library's default search is unbounded. Keep the synchronous Game entry finite.
const _ITERATION_LIMIT := 12000


static func build(nodes: Dictionary, edges: Array, layers: Array, distance: int,
		default_mode: int, override_mode: int) -> _GraphBasedGeneratorGrid2D:
	var level := _LevelDescriptionGrid2D.new()
	level.minimum_room_distance = distance
	if default_mode != -1:
		level.room_template_repeat_mode_default = default_mode
	level.room_template_repeat_mode_override = override_mode
	# Identity is local to this level, layer, effective mode and template entry.
	var templates: Dictionary[Vector2i, Array] = {}
	for id: String in nodes:
		var node: Dictionary = nodes[id]
		var mode: int = override_mode if override_mode != -1 else node.repeat_mode
		if mode == -1:
			mode = level.room_template_repeat_mode_default
		var key := Vector2i(node.edgar_layer, mode)
		if not templates.has(key):
			var choices := _templates(layers[key.x], mode)
			if choices.is_empty():
				return null
			templates[key] = choices
		var description := _RoomDescriptionGrid2D.new(node.is_corridor_room, templates[key])
		if not level.add_room(id, description):
			push_error("Edgar: %s" % level.error)
			return null
	for edge: Dictionary in edges:
		if not level.add_connection(edge.from_node, edge.to_node):
			push_error("Edgar: %s" % level.error)
			return null
	var config := _GraphBasedGeneratorConfig.new()
	config.early_stop_if_iterations_exceeded = _ITERATION_LIMIT
	return _GraphBasedGeneratorGrid2D.new(level, config)


static func _templates(layer: Dictionary, mode: int) -> Array[_RoomTemplateGrid2D]:
	var choices: Array[_RoomTemplateGrid2D] = []
	for name: String in layer:
		var link: Dictionary = layer[name]
		var points: Array[Vector2i] = []
		for point: Vector2 in link.boundary:
			points.append(Vector2i(point))
		# Host metadata is clockwise on screen; the library checks Cartesian winding.
		points.reverse()
		var polygon := _PolygonGrid2D.new(points)
		if not polygon.error.is_empty():
			push_error("Edgar: invalid template %s: %s" % [name, polygon.error])
			return []
		var doors: Array[_DoorGrid2D] = []
		for line: PackedVector2Array in link.doors:
			for i in range(1, line.size()):
				doors.append(_DoorGrid2D.new(Vector2i(line[i - 1]), Vector2i(line[i])))
		var transforms: Array[int] = []
		for transform: int in link.transformations:
			transforms.append(transform)
		var manual: RefCounted = _ManualDoorModeGrid2D.new(doors)
		choices.append(_RoomTemplateGrid2D.new(polygon, manual, name, mode, transforms))
	return choices
