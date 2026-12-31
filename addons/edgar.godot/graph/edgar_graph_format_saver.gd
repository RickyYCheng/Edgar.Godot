# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGraphFormatSaver
extends ResourceFormatSaver
## The editor places its own instance before the generic .tres saver.

const GraphFile := preload("internal/graph_file.gd")
const Graph := preload("edgar_graph_resource.gd")
var editor_priority := false


func _recognize(resource: Resource) -> bool:
	return (editor_priority or not Engine.is_editor_hint()) and resource != null and resource.get_script() == Graph


func _get_recognized_extensions(resource: Resource) -> PackedStringArray:
	return PackedStringArray([GraphFile.EXTENSION]) if _recognize(resource) else PackedStringArray()


static func _project_path(path: String) -> String:
	if path.begins_with("res://") or not path.is_absolute_path():
		return path
	return ProjectSettings.localize_path(path)


func _recognize_path(resource: Resource, path: String) -> bool:
	return _recognize(resource) and GraphFile.project_path(_project_path(path))


func _save(resource: Resource, path: String, _flags: int) -> Error:
	if not _recognize(resource):
		return ERR_FILE_UNRECOGNIZED
	return GraphFile.write(_project_path(path), resource.get_edgar_graph_data())
