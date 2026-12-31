# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends SceneTree
## One-time upgrade for graphs from the old importer. Run explicitly with
## --headless --script res://addons/edgar.godot/editor/internal/migrate_graphs.gd
## while the editor is closed. Only the generated sidecars are changed.

const GraphFile := preload("../../graph/internal/graph_file.gd")
var _migrated := 0
var _failed := 0


func _initialize() -> void:
	_visit("res://")
	print("Edgar graph upgrade: %d migrated, %d failed." % [_migrated, _failed])
	quit(0 if _failed == 0 else 1)


func _visit(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		_failed += 1
		push_error("Edgar: cannot read " + folder)
		return
	for name in dir.get_files():
		var path := folder.path_join(name)
		if not GraphFile.project_path(path) or not FileAccess.file_exists(path + ".import"):
			continue
		var result := _upgrade(path)
		if result == OK:
			_migrated += 1
		else:
			_failed += 1
			push_error("Edgar: could not upgrade %s (%s)" % [path, error_string(result)])
	for name in dir.get_directories():
		var child := folder.path_join(name)
		if not name.begins_with(".") and not dir.is_link(name) and not FileAccess.file_exists(child.path_join(".gdignore")):
			_visit(child)


static func _upgrade(path: String) -> Error:
	var settings := ConfigFile.new()
	var old_file := path + ".import"
	var new_file := path + ".uid"
	if settings.load(old_file) != OK or settings.get_value("remap", "importer", "") != "Edgar Graph Importer" \
			or settings.get_value("deps", "source_file", "") != path:
		return ERR_FILE_UNRECOGNIZED
	var uid: Variant = settings.get_value("remap", "uid", "")
	if not uid is String or not uid.begins_with("uid://"):
		return ERR_INVALID_DATA
	var id := ResourceUID.text_to_id(uid)
	if id == ResourceUID.INVALID_ID or ResourceUID.id_to_text(id) != uid or GraphFile.read(path).is_empty():
		return ERR_INVALID_DATA
	if ResourceUID.has_id(id) and ResourceUID.get_id_path(id) != path:
		return ERR_ALREADY_IN_USE
	if not FileAccess.file_exists(new_file):
		var file := FileAccess.open(new_file, FileAccess.WRITE)
		if file == null:
			return FileAccess.get_open_error()
		if not file.store_line(uid):
			return ERR_FILE_CANT_WRITE
		file.close()
	if FileAccess.get_file_as_string(new_file).strip_edges() != uid:
		return ERR_ALREADY_EXISTS
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(old_file))
