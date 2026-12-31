# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted
## The graph format contains data, never encoded Godot objects or script names to instantiate.

const EXTENSION := "edgar-graph"
const FIELDS := [
	"nodes", "edges", "layers", "layer_names", "minimum_room_distance",
	"room_template_repeat_mode_default", "room_template_repeat_mode_override",
]


static func project_path(path: String) -> bool:
	return path.get_extension() == EXTENSION and _project_file(path)


static func _project_file(path: String) -> bool:
	return path.begins_with("res://") and not path.contains("\\") and not path.substr(6).contains(":") \
		and ".." not in path.split("/") and path.simplify_path() == path and not path.get_file().is_empty()


static func _template_reference(value: Variant) -> bool:
	if not value is String:
		return false
	if value.begins_with("uid://"):
		var id := ResourceUID.text_to_id(value)
		if id == ResourceUID.INVALID_ID or ResourceUID.id_to_text(id) != value:
			return false
		# The first scan can see the graph before its templates are indexed.
		if not ResourceUID.has_id(id):
			return true
		value = ResourceUID.get_id_path(id)
	# The project may supply a proxy for other template formats.
	return _project_file(value) and value.get_extension().to_lower() not in ["gd", "gdc", "cs", "gdextension", EXTENSION]


static func read(path: String) -> Dictionary:
	if not project_path(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("Edgar: %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	var data: Variant = json.data
	if not data is Dictionary or not is_valid(data):
		return {}
	return data


static func write(path: String, data: Dictionary) -> Error:
	if not project_path(path):
		return ERR_UNAUTHORIZED
	if not is_valid(data):
		return ERR_INVALID_DATA
	var text := JSON.stringify(data, "\t", false, true) + "\n"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	return OK if file.store_string(text) else ERR_FILE_CANT_WRITE


# Check extension fields too. JSON.stringify otherwise coerces objects to
# strings, produces null for recursive containers and changes non-finite values.
static func _json_data(value: Variant, depth := 0) -> bool:
	if depth > 64:
		return false
	match typeof(value):
		TYPE_DICTIONARY:
			for key: Variant in value:
				if typeof(key) not in [TYPE_STRING, TYPE_STRING_NAME] or not _json_data(value[key], depth + 1):
					return false
		TYPE_ARRAY:
			for item: Variant in value:
				if not _json_data(item, depth + 1):
					return false
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_INT:
			return value >= -9007199254740991 and value <= 9007199254740991
		_:
			return value == null or value is bool or value is String
	return true


static func _integer(value: Variant, low: int, high: int) -> bool:
	return (value is int or (value is float and value == floorf(value))) \
		and value >= low and value <= high


static func _flag(value: Variant) -> bool:
	return value is bool or _integer(value, 0, 1)


## Only check what the editor needs to open the document without losing data.
## A graph under construction may still have empty layers or disconnected rooms.
static func is_valid(data: Dictionary) -> bool:
	if not data.get("nodes") is Dictionary or not data.get("edges") is Array \
			or not data.get("layers") is Array or not data.get("layer_names", []) is Array or not _json_data(data):
		return false
	if not _integer(data.get("minimum_room_distance", 0), 0, Vector2i.MAX.x):
		return false
	for setting in ["room_template_repeat_mode_default", "room_template_repeat_mode_override"]:
		# Older files may use null for the project default.
		if data.get(setting) != null and not _integer(data[setting], -1, 2):
			return false
	for key in data.nodes:
		var node: Variant = data.nodes[key]
		if not key is String or key.is_empty() or not node is Dictionary:
			return false
		var position: Variant = node.get("position_offset", {})
		if not position is Dictionary or typeof(position.get("x", 0)) not in [TYPE_FLOAT, TYPE_INT] \
				or typeof(position.get("y", 0)) not in [TYPE_FLOAT, TYPE_INT]:
			return false
		if not Vector2(position.get("x", 0), position.get("y", 0)).is_finite():
			return false
		if not _integer(node.get("edgar_layer", 0), 0, Vector2i.MAX.x) \
				or not _integer(node.get("repeat_mode", -1), -1, 2):
			return false
		for field in ["is_corridor_room", "is_pivot", "editor_flipped"]:
			if not _flag(node.get(field, false)):
				return false
	for edge in data.edges:
		if not edge is Dictionary or not data.nodes.has(edge.get("from_node")) or not data.nodes.has(edge.get("to_node")) \
				or not _flag(edge.get("editor_flipped", false)):
			return false
	for layer in data.layers:
		if not layer is Array or not layer.all(_template_reference):
			return false
	return data.get("layer_names", []).all(func(label): return label is String)
