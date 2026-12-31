# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## The built-in PackedScene reader also serves as the scene-only fallback.
## Inspect root metadata without running any scripts in the template.

const Metadata := preload("../../../kernel/internal/scene_metadata.gd")


static func accepts(template: String) -> bool:
	return Metadata.accepts(template)


static func load_room(template: String) -> Node:
	return load_room_cached(template, {})


static func load_room_cached(template: String, cache: Dictionary) -> Node:
	var scene: PackedScene = cache.get(template)
	if not scene:
		scene = Metadata.load_scene(template)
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
	var scene := Metadata.load_scene(template)
	return Metadata.get_value(scene, &"metadata/lnk") is Dictionary \
		and Metadata.get_value(scene, &"metadata/anchor") != null \
		and Metadata.get_value(scene, &"metadata/tile_size") != null


static func get_anchor(template: String) -> Vector2:
	var anchor: Variant = Metadata.get_value(Metadata.load_scene(template), &"metadata/anchor")
	return Vector2(anchor) if anchor is Vector2 or anchor is Vector2i else Vector2.ZERO


static func get_lnk(template: String) -> Dictionary:
	return Metadata.get_lnk(template)
