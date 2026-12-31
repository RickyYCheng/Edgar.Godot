# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## A consumer scene with no development plugins, examples or autoloads.

const FLOOR: EdgarGraphResource = preload("floor.edgar-graph")


func _ready() -> void:
	var renderer := EdgarRenderer2D.new()
	renderer.level = FLOOR
	renderer.seed = 27
	var valid := _check(renderer) and _check_fog()
	renderer.free()
	print("Startup graph ", "PASS" if valid else "FAIL")
	get_tree().quit(0 if valid else 1)


func _check(renderer: EdgarRenderer2D) -> bool:
	var uid := ResourceLoader.get_resource_uid(FLOOR.resource_path)
	if uid == ResourceUID.INVALID_ID or load(ResourceUID.id_to_text(uid)) != FLOOR:
		push_error("The graph UID must resolve to the preloaded resource.")
		return false
	var generator := EdgarGodotGenerator.from_resource(FLOOR)
	if not generator:
		return false
	var expected := generator.generate_layout_with_seed_injection(27)
	if expected.get("rooms", []).size() != 2:
		push_error("Expected two connected rooms.")
		return false
	for room: Dictionary in expected.rooms:
		room.edgar_layer = 0
		room.is_pivot = room.room == "Entry"
	if renderer.generate_layout() != expected or not FLOOR.nodes.Exit.is_empty():
		push_error("The renderer must use the same defaults without modifying the graph.")
		return false
	return true


func _check_fog() -> bool:
	var field := EdgarFogGrid.new(Vector2i(13, 9))
	field.paint_circle(Vector2i(5, 5), 3)
	var data := EdgarFogDataFormat.new()
	var restored := EdgarFogGrid.new(field.size)
	if not data.apply(restored, data.encode(field)) or data.encode(restored) != data.encode(field):
		push_error("Fog data must round-trip in a project with only the plugin installed.")
		return false
	return true
