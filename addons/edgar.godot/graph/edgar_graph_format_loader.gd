# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGraphFormatLoader
extends ResourceFormatLoader
## Godot registers named format scripts before loading game scenes or autoloads.

const GraphFile := preload("internal/graph_file.gd")
const Graph := preload("edgar_graph_resource.gd")


func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray([GraphFile.EXTENSION])


func _handles_type(type: StringName) -> bool:
	return type in [&"", &"Resource", &"EdgarGraphResource"]


func _recognize_path(path: String, type: StringName) -> bool:
	# GDExtension discovery reloads scripts while the editor probes other files.
	# Reject unrelated paths before calling into the graph script being reloaded.
	return path.ends_with("." + GraphFile.EXTENSION) and _handles_type(type) and GraphFile.project_path(path)


func _get_resource_type(path: String) -> String:
	return "Resource" if _recognize_path(path, &"") else ""


func _get_resource_script_class(path: String) -> String:
	return "EdgarGraphResource" if _recognize_path(path, &"") else ""


func _load(path: String, original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
	if not GraphFile.project_path(path) or (not original_path.is_empty() and not GraphFile.project_path(original_path)):
		return ERR_UNAUTHORIZED
	var data := GraphFile.read(path)
	if data.is_empty():
		return ERR_FILE_CORRUPT
	return Graph.from_dictionary(data)


func _get_dependencies(path: String, add_types: bool) -> PackedStringArray:
	var data := GraphFile.read(path)
	if data.is_empty():
		return PackedStringArray()
	var dependencies := {Graph.resource_path: "Script"}
	for layer: Array in data.layers:
		for reference: String in layer:
			# Tiled maps are source data consumed by the proxy, not Godot resources.
			if reference.begins_with("uid://") or reference.get_extension() in ["tscn", "scn"]:
				dependencies[reference] = "PackedScene"
	var result := PackedStringArray()
	for file: String in dependencies:
		var type: String = dependencies[file] if add_types else ""
		if not file.begins_with("uid://"):
			var uid := ResourceLoader.get_resource_uid(file)
			if uid != ResourceUID.INVALID_ID:
				result.append(ResourceUID.id_to_text(uid) + "::" + type + "::" + file)
				continue
		result.append(file + ("::" + type if add_types else ""))
	return result


func _rename_dependencies(path: String, renames: Dictionary) -> Error:
	var data := GraphFile.read(path)
	if data.is_empty():
		return ERR_FILE_CORRUPT
	var changed := false
	for layer: Array in data.layers:
		for index in layer.size():
			var reference: String = layer[index]
			if reference.begins_with("res://") and renames.has(reference):
				layer[index] = renames[reference]
				changed = true
	return GraphFile.write(path, data) if changed else OK
