# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Game and editor bridge to the built-in GDScript kernel. Avoid parse-time dependencies
## so a stripped managed/native consumer can still import the public scripts.

const _ROOT := "res://addons/edgar.godot/kernel/edgar.gdscript/edgar/"
const _MODULES := {
	"LevelDescriptionGrid2D": _ROOT + "grid/level_description_grid_2d.gd",
	"RoomDescriptionGrid2D": _ROOT + "grid/room_description_grid_2d.gd",
	"RoomTemplateGrid2D": _ROOT + "grid/room_template_grid_2d.gd",
	"PolygonGrid2D": _ROOT + "geometry/polygon_grid_2d.gd",
	"DoorGrid2D": _ROOT + "doors/door_grid_2d.gd",
	"ManualDoorModeGrid2D": _ROOT + "doors/manual_door_mode_grid_2d.gd",
	"GraphBasedGeneratorConfiguration": _ROOT + "solver/graph_based_generator_configuration.gd",
	"GraphBasedGeneratorGrid2D": _ROOT + "grid/graph_based_generator_grid_2d.gd",
}
# The library's default search is unbounded. Keep the synchronous Game entry finite.
const _ITERATION_LIMIT := 12000

var _generator: RefCounted


static func is_available() -> bool:
	for path: String in _MODULES.values():
		if not ResourceLoader.exists(path, "GDScript"):
			return false
	if Engine.is_editor_hint():
		# Cold imports may have files on disk before their global classes are registered.
		var pending := _MODULES.duplicate()
		for entry in ProjectSettings.get_global_class_list():
			if pending.get(entry["class"]) == entry.path:
				pending.erase(entry["class"])
		return pending.is_empty()
	return true


static func cons(nodes: Dictionary, edges: Array, layers: Array, distance: int,
		default_mode: int, override_mode: int) -> RefCounted:
	if not is_available():
		push_error("Edgar: the built-in GDScript kernel is missing or has not finished importing.")
		return null
	var api: Dictionary[String, GDScript] = {}
	for key: String in _MODULES:
		var script := ResourceLoader.load(_MODULES[key], "GDScript") as GDScript
		# In the editor non-tool RefCounted scripts report can_instantiate() == false
		# even though explicit .new() works. Only allow the known classes at these paths.
		if script == null or script.get_global_name() != key or script.is_abstract() \
				or not ClassDB.is_parent_class(script.get_instance_base_type(), &"RefCounted") \
				or (not Engine.is_editor_hint() and not script.can_instantiate()):
			push_error("Edgar: cannot load GDScript module %s." % _MODULES[key])
			return null
		api[key] = script

	var level: RefCounted = api.LevelDescriptionGrid2D.new()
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
			var choices := _templates(api, layers[key.x], mode)
			if choices.is_empty():
				return null
			templates[key] = choices
		var description: RefCounted = api.RoomDescriptionGrid2D.new(node.is_corridor_room, templates[key])
		if not level.add_room(id, description):
			push_error("Edgar: %s" % level.error)
			return null
	for edge: Dictionary in edges:
		if not level.add_connection(edge.from_node, edge.to_node):
			push_error("Edgar: %s" % level.error)
			return null
	var config: RefCounted = api.GraphBasedGeneratorConfiguration.new()
	config.early_stop_if_iterations_exceeded = _ITERATION_LIMIT
	var adapter := new()
	adapter._generator = api.GraphBasedGeneratorGrid2D.new(level, config)
	return adapter


static func _templates(api: Dictionary[String, GDScript], layer: Dictionary, mode: int) -> Array:
	# RoomDescriptionGrid2D requires an Array[RoomTemplateGrid2D] even for dynamic calls.
	var choices := Array([], TYPE_OBJECT, &"RefCounted", api.RoomTemplateGrid2D)
	for name: String in layer:
		var link: Dictionary = layer[name]
		var points: Array[Vector2i] = []
		for point: Vector2 in link.boundary:
			points.append(Vector2i(point))
		# Host metadata is clockwise on screen; the library checks Cartesian winding.
		points.reverse()
		var polygon: RefCounted = api.PolygonGrid2D.new(points)
		if not polygon.error.is_empty():
			push_error("Edgar: invalid template %s: %s" % [name, polygon.error])
			return []
		var doors := []
		for line: PackedVector2Array in link.doors:
			for i in range(1, line.size()):
				doors.append(api.DoorGrid2D.new(Vector2i(line[i - 1]), Vector2i(line[i])))
		var transforms: Array[int] = []
		for transform: int in link.transformations:
			transforms.append(transform)
		var manual: RefCounted = api.ManualDoorModeGrid2D.new(doors)
		choices.append(api.RoomTemplateGrid2D.new(polygon, manual, name, mode, transforms))
	return choices


func inject_seed(seed: Variant) -> void:
	_apply_seed(seed)


func _apply_seed(value: Variant) -> bool:
	if not _generator or is_generating():
		return false
	if not (value is int or (value is float and is_finite(value) and value == floorf(value))) \
			or value < -2147483648 or value > 0xffffffff:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = int(value) if value <= 0x7fffffff else int(value) - 0x100000000
	_generator.inject_random_generator(rng)
	return true


func generate_layout_with_seed_injection(seed: Variant) -> Dictionary:
	return generate_layout() if _apply_seed(seed) else {}


func generate_layout() -> Dictionary:
	if not _generator or is_generating():
		return {}
	return _encode(_generator.generate_layout())


func begin_generation(seed: Variant = null) -> bool:
	if not _generator or is_generating() or (seed != null and not _apply_seed(seed)):
		return false
	return _generator.begin_generation()


func step_generation(max_iterations := 64, max_milliseconds := 2) -> Dictionary:
	if not _generator:
		return {"done": true, "status": "idle", "iterations": 0, "elapsed_ms": 0, "layout": {}, "error": ""}
	var report: Dictionary = _generator.step(max_iterations, max_milliseconds)
	report.layout = _encode(report.layout)
	report.get_or_add("error", "")
	return report


func is_generating() -> bool:
	return _generator != null and _generator.is_generating()


func cancel_generation() -> void:
	if _generator:
		_generator.cancel_generation()


static func _encode(layout: RefCounted) -> Dictionary:
	if not layout:
		return {}
	var rooms: Array[Dictionary] = []
	for room: RefCounted in layout.rooms:
		var doors: Array[Dictionary] = []
		for door: RefCounted in room.doors:
			doors.append({
				"from_room": door.from_room, "to_room": door.to_room,
				"door_line": {"from": Vector2(door.door_line.from), "to": Vector2(door.door_line.to)},
			})
		rooms.append({
			"room": room.room, "position": Vector2(room.position), "outline": room.outline.get_points(),
			"is_corridor": room.is_corridor, "transformation": room.transformation,
			"doors": doors, "template": room.room_template.name,
		})
	return {"rooms": rooms}
