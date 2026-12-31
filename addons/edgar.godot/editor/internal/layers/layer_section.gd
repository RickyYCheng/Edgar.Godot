# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends PanelContainer

signal add_pressed(layer_index: int)
signal browse_pressed(layer_index: int, file_index: int)
signal remove_pressed(layer_index: int, file_index: int)
signal rename_pressed(layer_index: int, new_name: String)
signal delete_pressed(layer_index: int)

const SceneMetadata := preload("../../../kernel/internal/scene_metadata.gd")
const LayerFileRow := preload("layer_file_row.gd")
const FILE_ROW_SCENE := preload("layer_file_row.tscn")

@onready var rename_edit: LineEdit = $"SectionVBox/Header/HeaderHBox/RenameEdit"
@onready var warn_label: Label = $"SectionVBox/Header/HeaderHBox/WarnLabel"
@onready var count_label: Label = $"SectionVBox/Header/HeaderHBox/CountLabel"
@onready var rename_button: Button = $"SectionVBox/Header/HeaderHBox/RenameButton"
@onready var delete_button: Button = $"SectionVBox/Header/HeaderHBox/DeleteButton"
@onready var cancel_button: Button = $"SectionVBox/Header/HeaderHBox/CancelButton"
@onready var files_vbox: VBoxContainer = $"SectionVBox/ContentMargin/ContentVBox/FilesVBox"
@onready var add_button: Button = $"SectionVBox/ContentMargin/ContentVBox/AddButton"
@onready var collapse_button: Button = $"SectionVBox/Header/HeaderHBox/CollapseButton"
@onready var content_margin: MarginContainer = $"SectionVBox/ContentMargin"
@onready var header_panel: PanelContainer = $"SectionVBox/Header"

var layer_index: int = -1
var _collapsed: bool = false
var _renaming: bool = false


func _ready() -> void:
	_apply_theme()
	theme_changed.connect(_apply_theme, CONNECT_DEFERRED)
	add_button.pressed.connect(_on_add)
	collapse_button.pressed.connect(_on_collapse_toggle)
	rename_button.pressed.connect(_on_rename_start)
	delete_button.pressed.connect(_on_delete)
	# Cancel must not take focus and submit the edit before its click arrives.
	cancel_button.pressed.connect(_cancel_rename)
	rename_edit.text_submitted.connect(_on_rename_submitted)
	rename_edit.focus_exited.connect(finish_rename)
	rename_edit.gui_input.connect(_on_rename_input)
	rename_edit.minimum_size_changed.connect(_size_header)
	collapse_button.minimum_size_changed.connect(_size_header)


func set_layer_name(layer_name: String) -> void:
	collapse_button.text = layer_name
	collapse_button.tooltip_text = layer_name
	rename_edit.text = layer_name


func setup(p_layer_index: int, layer_name: String, files: Array) -> void:
	layer_index = p_layer_index
	set_layer_name(layer_name)
	_size_header()

	count_label.text = "(%d)" % files.size()
	for child in files_vbox.get_children():
		files_vbox.remove_child(child)
		child.queue_free()

	warn_label.visible = false
	for index in files.size():
		var path := SceneMetadata.resolve(files[index])
		var available := path.begins_with("res://") and FileAccess.file_exists(path)
		if not available:
			warn_label.visible = true
		var row: LayerFileRow = FILE_ROW_SCENE.instantiate()
		files_vbox.add_child(row)
		row.setup(layer_index, index, path, available)
		row.browse_pressed.connect(_on_row_browse)
		row.remove_pressed.connect(_on_row_remove)


func _on_add() -> void:
	add_pressed.emit(layer_index)


func _on_row_browse(layer_idx: int, file_idx: int) -> void:
	browse_pressed.emit(layer_idx, file_idx)


func _on_row_remove(layer_idx: int, file_idx: int) -> void:
	remove_pressed.emit(layer_idx, file_idx)


func _on_collapse_toggle() -> void:
	_collapsed = not _collapsed
	content_margin.visible = not _collapsed
	_update_collapse_icon()


func _update_collapse_icon() -> void:
	if _collapsed:
		collapse_button.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")
	else:
		collapse_button.icon = get_theme_icon("GuiTreeArrowDown", "EditorIcons")


func _size_header() -> void:
	header_panel.custom_minimum_size.y = maxf(
		collapse_button.get_combined_minimum_size().y, rename_edit.get_combined_minimum_size().y)


func _set_renaming(active: bool) -> void:
	_renaming = active
	collapse_button.visible = not active
	rename_button.visible = not active
	delete_button.visible = not active
	cancel_button.visible = active
	rename_edit.visible = active


func _on_rename_start() -> void:
	_set_renaming(true)
	rename_edit.text = collapse_button.text
	rename_edit.grab_focus()
	rename_edit.select_all()


func _cancel_rename() -> void:
	_set_renaming(false)
	rename_edit.text = collapse_button.text


func _on_rename_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		rename_edit.accept_event()
		_cancel_rename()


func _on_rename_submitted(new_text: String) -> void:
	if not _renaming:
		return
	_set_renaming(false)
	var text := new_text.strip_edges()
	if text != "" and text != collapse_button.text:
		rename_pressed.emit(layer_index, text)


func has_pending_rename() -> bool:
	var text := rename_edit.text.strip_edges()
	return _renaming and not text.is_empty() and text != collapse_button.text


func finish_rename() -> void:
	if _renaming:
		_on_rename_submitted(rename_edit.text)


func _on_delete() -> void:
	delete_pressed.emit(layer_index)


func _apply_theme() -> void:
	_update_collapse_icon()
	rename_button.icon = get_theme_icon("Edit", "EditorIcons")
	delete_button.icon = get_theme_icon("Remove", "EditorIcons")
	cancel_button.icon = get_theme_icon("Close", "EditorIcons")
	add_button.icon = get_theme_icon("Add", "EditorIcons")
	collapse_button.add_theme_font_override("font", get_theme_font("font", "HeaderSmall"))
	var panel := get_theme_stylebox("panel") as StyleBoxFlat
	if has_theme_color("base_color", "Editor"):
		var base := get_theme_color("base_color", "Editor")
		if panel.bg_color != base:
			panel.bg_color = base
	var style := get_theme_stylebox("normal", "Button").duplicate() as StyleBox
	style.set_content_margin_all(0)
	header_panel.add_theme_stylebox_override("panel", style)
	var indent := collapse_button.icon.get_width() + collapse_button.get_theme_constant("h_separation")
	content_margin.add_theme_constant_override("margin_left", indent)
