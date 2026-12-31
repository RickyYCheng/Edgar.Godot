# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

const DEFAULTS := preload("colors.tres")
const PREFIX := "Edgar/editor_colors/"
const GROUP := &"EdgarEditor"


static func register() -> void:
	for key in DEFAULTS.get_color_list(GROUP):
		var path := PREFIX + key
		var initial := DEFAULTS.get_color(key, GROUP)
		if not ProjectSettings.has_setting(path):
			ProjectSettings.set_setting(path, initial)
		ProjectSettings.add_property_info({"name": path, "type": TYPE_COLOR})
		ProjectSettings.set_initial_value(path, initial)
		ProjectSettings.set_as_basic(path, true)


static func color(key: StringName) -> Color:
	var value: Variant = ProjectSettings.get_setting(PREFIX + key, null)
	return value if value is Color else DEFAULTS.get_color(key, GROUP)


# Line2D and Polygon2D draw their own fill. Track the last inherited value so
# a hand-picked scene color survives changes to the project's palette.
var _item: CanvasItem
var _property: StringName
var _key: StringName
var _inherited: Color


func _init(item: CanvasItem, property: StringName, key: StringName) -> void:
	_item = item
	_property = property
	_key = key
	_inherited = ClassDB.class_get_property_default_value(item.get_class(), property)
	# A newly created scene can be edited and packed before the first mount.
	_watch()
	item.tree_entered.connect(_watch)
	item.tree_exiting.connect(_unwatch)


func _watch() -> void:
	if not ProjectSettings.settings_changed.is_connected(_refresh):
		ProjectSettings.settings_changed.connect(_refresh)
		_refresh()


func _unwatch() -> void:
	ProjectSettings.settings_changed.disconnect(_refresh)


func _refresh() -> void:
	if not is_instance_valid(_item) or not ProjectSettings.settings_changed.is_connected(_refresh):
		return
	var previous := _inherited
	_inherited = color(_key)
	if previous != _inherited and _item.get(_property).is_equal_approx(previous):
		_item.set(_property, _inherited)
	_item.queue_redraw()


func override_color() -> Variant:
	var current: Color = _item.get(_property)
	return null if current.is_equal_approx(_inherited) else current
