# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## The built-in PackedScene reader also serves as the scene-only fallback.
## Inspect root metadata without running any scripts in the template.


static func accepts(template: String) -> bool:
	if template.begins_with("uid://"):
		var id := ResourceUID.text_to_id(template)
		if not ResourceUID.has_id(id):
			return false
		template = ResourceUID.get_id_path(id)
	return template.begins_with("res://") and not template.contains("..") \
		and template.get_extension() in ["tscn", "scn"] and ResourceLoader.exists(template, "PackedScene")


static func _scene(template: String) -> PackedScene:
	if not accepts(template):
		return null
	return ResourceLoader.load(template, "PackedScene") as PackedScene


static func load_room(template: String) -> Node:
	return load_room_cached(template, {})


static func load_room_cached(template: String, cache: Dictionary) -> Node:
	var scene: PackedScene = cache.get(template)
	if not scene:
		scene = _scene(template)
		if not scene or not scene.can_instantiate():
			return null
		cache[template] = scene
	var room := scene.instantiate()
	# PackedScene shares metadata dictionaries between instances.
	if room and room.has_meta("lnk"):
		var link: Variant = room.get_meta("lnk")
		if link is Dictionary:
			room.set_meta("lnk", link.duplicate(true))
	return room


static func has_room_metadata(template: String) -> bool:
	var scene := _scene(template)
	return _metadata(scene, &"metadata/lnk") is Dictionary \
		and _metadata(scene, &"metadata/anchor") != null \
		and _metadata(scene, &"metadata/tile_size") != null


static func _metadata(scene: PackedScene, key: StringName) -> Variant:
	var state := scene.get_state() if scene else null
	# An inherited scene only stores its overrides. Look up each key
	# independently so an anchor override can reuse the base geometry.
	while state and state.get_node_count() > 0:
		for i in state.get_node_property_count(0):
			if state.get_node_property_name(0, i) == key:
				return state.get_node_property_value(0, i)
		state = state.get_base_scene_state()
	return null


static func get_anchor(template: String) -> Vector2:
	var anchor: Variant = _metadata(_scene(template), &"metadata/anchor")
	return Vector2(anchor) if anchor is Vector2 or anchor is Vector2i else Vector2.ZERO


static func get_lnk(template: String) -> Dictionary:
	var link: Variant = _metadata(_scene(template), &"metadata/lnk")
	# The scene cache owns the original nested arrays.
	return link.duplicate(true) if link is Dictionary else {}
