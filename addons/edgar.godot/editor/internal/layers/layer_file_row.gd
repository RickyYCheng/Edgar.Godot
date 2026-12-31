# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends PanelContainer

signal browse_pressed(layer_index: int, file_index: int)
signal remove_pressed(layer_index: int, file_index: int)

@onready var file_icon: TextureRect = $"RowHBox/FileIcon"
@onready var path_label: Label = $"RowHBox/PathLabel"
@onready var browse_button: Button = $"RowHBox/BrowseButton"
@onready var remove_button: Button = $"RowHBox/RemoveButton"

var layer_index: int = -1
var file_index: int = -1
var _available := true


func _ready() -> void:
	_update_theme()
	theme_changed.connect(_update_theme, CONNECT_DEFERRED)
	browse_button.pressed.connect(_on_browse)
	remove_button.pressed.connect(_on_remove)


func setup(p_layer_index: int, p_file_index: int, path: String, file_exists: bool) -> void:
	layer_index = p_layer_index
	file_index = p_file_index
	path_label.text = path.get_file()
	path_label.tooltip_text = path
	_available = file_exists
	_update_theme()


func _update_theme() -> void:
	browse_button.icon = get_theme_icon("Folder", "EditorIcons")
	remove_button.icon = get_theme_icon("Remove", "EditorIcons")
	if not _available:
		path_label.add_theme_color_override("font_color", get_theme_color(&"error_color", &"Editor"))
		file_icon.texture = get_theme_icon("FileBroken", "EditorIcons")
		return
	path_label.remove_theme_color_override("font_color")
	match path_label.text.get_extension().to_lower():
		"tscn", "scn", "tmj", "tmx":
			file_icon.texture = get_theme_icon("PackedScene", "EditorIcons")
		_:
			file_icon.texture = get_theme_icon("File", "EditorIcons")


func _on_browse() -> void:
	browse_pressed.emit(layer_index, file_index)


func _on_remove() -> void:
	remove_pressed.emit(layer_index, file_index)
