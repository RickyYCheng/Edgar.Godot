# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## Read a PackedScene's root properties without instantiating the scene.
## Available to standalone kernels even if the editor and rendering are omitted.


static func resolve(reference: String) -> String:
	if reference.begins_with("uid://"):
		var id := ResourceUID.text_to_id(reference)
		if ResourceUID.has_id(id):
			return ResourceUID.get_id_path(id)
	return reference


static func accepts(template: String) -> bool:
	template = resolve(template)
	return template.begins_with("res://") and ".." not in template.split("/") and not template.contains("\\") \
		and template.get_extension() in ["tscn", "scn"] and ResourceLoader.exists(template, "PackedScene")


static func load_scene(template: String) -> PackedScene:
	if not accepts(template):
		return null
	return ResourceLoader.load(template, "PackedScene") as PackedScene


static func get_value(scene: PackedScene, key: StringName) -> Variant:
	var state := scene.get_state() if scene else null
	# An inherited scene only stores its overrides. Look up each key
	# independently so an anchor override can reuse the base geometry.
	while state and state.get_node_count() > 0:
		for i in state.get_node_property_count(0):
			if state.get_node_property_name(0, i) == key:
				return state.get_node_property_value(0, i)
		state = state.get_base_scene_state()
	return null


static func get_lnk(template: String) -> Dictionary:
	var link: Variant = get_value(load_scene(template), &"metadata/lnk")
	# The scene cache owns the original nested arrays.
	return link.duplicate(true) if link is Dictionary else {}
