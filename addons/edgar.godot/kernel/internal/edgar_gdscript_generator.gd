# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Game and editor bridge to the built-in GDScript kernel. Avoid parse-time dependencies
## so a stripped managed/native consumer can still import the public scripts.

const _BUILDER := "res://addons/edgar.godot/kernel/edgar.gdscript/internal/level_builder.gd"

var _generator: RefCounted


static func is_available() -> bool:
	return ResourceLoader.exists(_BUILDER, "GDScript")


static func cons(nodes: Dictionary, edges: Array, layers: Array, distance: int,
		default_mode: int, override_mode: int) -> RefCounted:
	if not is_available():
		push_error("Edgar: the built-in GDScript kernel is missing or has not finished importing.")
		return null
	var builder := ResourceLoader.load(_BUILDER, "GDScript") as GDScript
	if not builder or not builder.has_method(&"build"):
		push_error("Edgar: cannot load the GDScript level builder.")
		return null
	var generator: RefCounted = builder.build(nodes, edges, layers, distance, default_mode, override_mode)
	if not generator:
		return null
	var adapter := new()
	adapter._generator = generator
	return adapter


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
