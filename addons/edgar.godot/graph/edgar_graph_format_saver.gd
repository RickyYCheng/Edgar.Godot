# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGraphFormatSaver
extends ResourceFormatSaver
## The editor places its own instance before the generic .tres saver.

const GraphFile := preload("internal/graph_file.gd")
const Graph := preload("edgar_graph_resource.gd")
var _editor_save: Callable


func _recognize(resource: Resource) -> bool:
	return (not Engine.is_editor_hint() or _editor_save.is_valid()) and resource != null and resource.get_script() == Graph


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
	path = _project_path(path)
	if _editor_save.is_valid():
		return _editor_save.call(resource, path)
	return GraphFile.write(path, resource.get_edgar_graph_data())
