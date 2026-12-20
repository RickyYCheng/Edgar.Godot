# MIT License
#
# Copyright (c) 2025 RickyYC
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

@tool
extends EditorImportPlugin

func _get_importer_name() -> String:
	return "Edgar Graph Importer"

func _get_visible_name() -> String:
	return "Edgar Graph Importer"

func _get_recognized_extensions() -> PackedStringArray:
	return ["edgar-graph"]

func _get_save_extension() -> String:
	return "tres"

func _get_resource_type() -> String:
	return "EdgarGraphResource"

func _get_priority() -> float:
	return 0.11

func _get_preset_count() -> int:
	return 0

func _get_preset_name(preset_index: int) -> String:
	return ""

func _get_option_visibility(path: String, option_name: StringName, options: Dictionary) -> bool:
	return true

func _get_import_options(path: String, preset_index: int) -> Array:
	return []

func _get_import_order() -> int:
	return 98

func _import(source_file: String, save_path: String, options: Dictionary, platform_variants: Array, gen_files: Array) -> Error:
	var json := _read_json(source_file)
	if json.is_empty():
		return FAILED

	var res := _create_resource(source_file, json)
	var ret := ResourceSaver.save(res, save_path + "." + _get_save_extension())
	return ret

static func _read_json(source_file: String) -> Dictionary:
	if !FileAccess.file_exists(source_file):
		printerr("Import file '" + source_file + "' not found!")
		return {}

	var file := FileAccess.open(source_file, FileAccess.READ)
	if file == null:
		return {}

	var text := file.get_as_text()
	var json_obj := JSON.new()
	var err := json_obj.parse(text)
	if err != Error.OK:
		push_error("Edgar: %s line %d: %s" % [source_file, json_obj.get_error_line(), json_obj.get_error_message()])
		return {}
	var data: Variant = json_obj.data
	if not data is Dictionary or not data.get("nodes") is Dictionary or not data.get("edges") is Array \
			or not data.get("layers") is Array or not data.get("layer_names", []) is Array:
		push_error("Edgar: expected nodes, edges and layers in " + source_file)
		return {}
	if not _valid_structure(data):
		push_error("Edgar: invalid room, connection or template list in " + source_file)
		return {}
	return data


## Only check what the editor needs to open the document without losing data.
## A graph under construction may still have empty layers or disconnected rooms.
static func _valid_structure(data: Dictionary) -> bool:
	for key in data.nodes:
		var node: Variant = data.nodes[key]
		if not key is String or key.is_empty() or not node is Dictionary:
			return false
		var position: Variant = node.get("position_offset", {})
		if not position is Dictionary or typeof(position.get("x", 0)) not in [TYPE_FLOAT, TYPE_INT] \
				or typeof(position.get("y", 0)) not in [TYPE_FLOAT, TYPE_INT]:
			return false
		for field in ["edgar_layer", "is_corridor_room", "is_pivot", "repeat_mode"]:
			if typeof(node.get(field, 0)) not in [TYPE_BOOL, TYPE_FLOAT, TYPE_INT]:
				return false
	for edge in data.edges:
		if not edge is Dictionary or not data.nodes.has(edge.get("from_node")) or not data.nodes.has(edge.get("to_node")):
			return false
	for layer in data.layers:
		if not layer is Array or not layer.all(func(path): return path is String):
			return false
	return data.get("layer_names", []).all(func(label): return label is String)


static func _create_resource(source_file: String, json: Dictionary) -> EdgarGraphResource:
	var res := EdgarGraphResource.new()
	res.set_meta("source_file", source_file)
	res.set_meta("is_edgar_graph", true)
	res.set_meta("nodes", json["nodes"])
	res.set_meta("edges", json["edges"])
	res.set_meta("layers", json["layers"])

	# layer_names: migrate from ProjectSettings if missing
	var layer_names: Array = json.get("layer_names", []).duplicate()
	while layer_names.size() < maxi(1, json["layers"].size()):
		var index := layer_names.size() + 1
		var fallback := str(ProjectSettings.get_setting("layer_names/edgar/layer_%d" % index, ""))
		layer_names.append(fallback if not fallback.is_empty() else "Layer %d" % index)
	res.set_meta("layer_names", layer_names)

	res.set_meta("minimum_room_distance", json.get("minimum_room_distance", 0))
	res.set_meta("room_template_repeat_mode_default", json.get("room_template_repeat_mode_default", 2))
	res.set_meta("room_template_repeat_mode_override", json.get("room_template_repeat_mode_override", -1))

	return res

static func import_external(source_file: String) -> EdgarGraphResource:
	var json := _read_json(source_file)
	if json.is_empty():
		return null

	var res := _create_resource(source_file, json)
	return res
