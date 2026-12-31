# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted

const Importer := preload("../../../../third_party/yati/Importer.gd")
const TemplateMetadata := preload("template_metadata.gd")
const SceneTemplate := preload("../scene_template.gd")
const POST_PROCESSOR_PATH := "res://addons/edgar.godot/templates/2d/internal/yati/post_processor.gd"

enum TEMPLATE_TYPE { INVALID, TILED, SCENE }


static func _is_tiled(template: String) -> bool:
	return template.begins_with("res://") and template.get_extension() in ["tmj", "tmx"] \
		and ".." not in template.split("/") and not template.contains("\\") and template.simplify_path() == template


static func parse_template_type(template: String) -> TEMPLATE_TYPE:
	if _is_tiled(template):
		return TEMPLATE_TYPE.TILED
	return TEMPLATE_TYPE.SCENE if SceneTemplate.accepts(template) else TEMPLATE_TYPE.INVALID


static func load_room(template: String, post_processor := POST_PROCESSOR_PATH) -> Node:
	if not _is_tiled(template):
		return SceneTemplate.load_room(template)
	if not FileAccess.file_exists(template):
		return null
	return Importer.new().import_with_post_processing(template, post_processor) as Node


static func load_room_cached(template: String, cache: Dictionary) -> Node:
	if not _is_tiled(template):
		return SceneTemplate.load_room_cached(template, cache)
	# Every copy is made during preparation, before any post-processing
	# callback can modify the first imported room.
	if is_instance_valid(cache.get(template)):
		return cache[template].duplicate()
	var room := load_room(template)
	if room:
		cache[template] = room
	return room


static func get_anchor(template: String) -> Vector2:
	if _is_tiled(template):
		return TemplateMetadata.parse(template).get("anchor", Vector2.ZERO)
	return SceneTemplate.get_anchor(template)


static func get_lnk(template: String) -> Dictionary:
	if _is_tiled(template):
		return TemplateMetadata.parse(template).get("lnk", {})
	return SceneTemplate.get_lnk(template)
