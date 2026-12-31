# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Exercise the actual Inspector in a disposable project, including a fresh editor process.

const SCENE := "res://inspector_modes.tscn"
const Sight := EdgarFogOfWar2D.ObserverMode
const Source := EdgarLoadableRenderer2D.StreamMode
const Clock := EdgarLoadableRenderer2D.UnloadClock
const Timing := EdgarFogSync.Timing

var _check: Callable
var _frames: Callable


func run(create: bool, check: Callable, frames: Callable) -> void:
	_check = check
	_frames = frames
	if create and not _make_scene():
		return
	EditorInterface.open_scene_from_path(SCENE)
	await _frames.call(8)
	var root := EditorInterface.get_edited_scene_root()
	if not _check.call(root and root.scene_file_path == SCENE, "open mode fixture"):
		return
	await _check_sight(root.get_node("Fog"), create)
	await _check_stream(root.get_node("Stream"), create)
	await _check_schedule(root.get_node("Sync"), create)
	if create:
		# A headless editor can save scenes without capturing a viewport thumbnail.
		var original := FileAccess.get_file_as_bytes(SCENE)
		EditorInterface.save_scene_as(SCENE, false)
		_check.call(FileAccess.get_file_as_bytes(SCENE) != original, "save inactive fields")
	await _check_stream_config("res://examples/streaming/room_by_room.tscn", create)
	await _check_stream_config("res://examples/multiplayer/two_wicks.tscn", create)
	EditorInterface.inspect_object(null)


func _make_scene() -> bool:
	if not _check.call(not FileAccess.file_exists(SCENE), "unused scene path"):
		return false
	var root := Node2D.new()
	root.name = "Modes"
	var view := EdgarFogOfWar2D.new()
	var stream := EdgarLoadableRenderer2D.new()
	var sync := EdgarFogSync.new()
	var walls := TileMapLayer.new()
	var eye := Node2D.new()
	for child: Node in [view, stream, sync, walls, eye]:
		root.add_child(child)
		child.owner = root
	view.name = "Fog"
	stream.name = "Stream"
	sync.name = "Sync"
	walls.name = "Walls"
	eye.name = "Eye"
	view.observer = eye
	view.blocker_layer = walls
	stream.target = eye
	var scene := PackedScene.new()
	var packed := scene.pack(root)
	root.free()
	if not _check.call(packed == OK and ResourceSaver.save(scene, SCENE) == OK, "save mode fixture"):
		return false
	EditorInterface.get_resource_filesystem().update_file(SCENE)
	return true


func _check_sight(view: EdgarFogOfWar2D, create: bool) -> void:
	var cells := [&"vision_radius", &"blocker_layer", &"blocker_property", &"blocker_refresh_interval"]
	var brush := [&"brush_radius", &"sweep_limit"]
	await _select(view)
	if create:
		_fields(view, cells, brush)
		await _edit(view, &"vision_radius", 17)
		await _edit(view, &"observer_mode", Sight.RADIUS)
		_fields(view, brush, cells)
		await _edit(view, &"brush_radius", 33.5)
	else:
		_fields(view, brush, cells)
		_check.call(view.observer_mode == Sight.RADIUS and view.brush_radius == 33.5, "radius restored")
		await _edit(view, &"observer_mode", Sight.CELL_SIGHT)
		_fields(view, cells, brush)
		_check.call(view.vision_radius == 17, "hidden vision radius restored")
		_check.call(view.blocker_layer == view.get_node("../Walls"), "hidden wall layer restored")


func _check_stream(stream: EdgarLoadableRenderer2D, create: bool) -> void:
	var targets := [&"target", &"targets"]
	await _select(stream)
	if create:
		_fields(stream, [&"include_viewport", &"activation_area"], targets + [&"unload_clock"])
		await _edit(stream, &"stream_mode", Source.TARGET)
		_fields(stream, targets + [&"include_viewport"], [])
		await _edit(stream, &"include_viewport", true)
		await _edit(stream, &"unload_delay", 1.5)
		await _edit(stream, &"unload_clock", Clock.MANUAL)
		await _edit(stream, &"unload_delay", 0.0)
		await _edit(stream, &"stream_mode", Source.VIEWPORT)
	_fields(stream, [&"activation_area", &"unload_delay"], targets + [&"include_viewport", &"unload_clock"])
	if not create:
		_check.call(stream.stream_mode == Source.VIEWPORT and stream.include_viewport, "secondary camera setting retained")
		await _edit(stream, &"stream_mode", Source.TARGET)
		await _edit(stream, &"unload_delay", 0.5)
		_fields(stream, targets + [&"include_viewport", &"unload_clock"], [])
		_check.call(stream.target == stream.get_node("../Eye"), "hidden target restored")
		_check.call(stream.unload_clock == Clock.MANUAL, "hidden clock restored")


func _check_schedule(sync: EdgarFogSync, create: bool) -> void:
	await _select(sync)
	_check.call(sync.timing == (Timing.ON_CHANGE if create else Timing.MANUAL), "initial schedule")
	_fields(sync, [&"timing", &"codec"], [&"interval"])
	await _edit(sync, &"timing", Timing.INTERVAL)
	if create:
		await _edit(sync, &"interval", 1.75)
		await _edit(sync, &"timing", Timing.MANUAL)
		_fields(sync, [&"timing"], [&"interval"])
	else:
		_fields(sync, [&"interval"], [])
		_check.call(sync.interval == 1.75, "hidden interval restored")
	_check.call(not sync.is_processing(), "no network clock in editor")


func _check_stream_config(example: String, create: bool) -> void:
	var copy := "res://contract_" + example.get_file()
	if create and not _check.call(not FileAccess.file_exists(copy), "unused example copy"):
		return
	var path := example if create else copy
	EditorInterface.open_scene_from_path(path)
	await _frames.call(8)
	var root := EditorInterface.get_edited_scene_root()
	if not _check.call(root and root.scene_file_path == path, "open " + path):
		return
	await _select(root)
	if not _check.call(_rows(root).has(&"stream_config"), "Stream Config on " + example):
		return
	var config := root.get(&"stream_config") as Resource
	if not _check.call(config and config.resource_local_to_scene, "scene-local stream config"):
		return
	EditorInterface.edit_resource(config)
	await _frames.call(5)
	_fields(config, [&"preload_margin", &"unload_margin", &"room_hops", &"include_viewport"], [])
	if create:
		await _edit(config, &"preload_margin", 14.5)
		EditorInterface.save_scene_as(copy, false)
		EditorInterface.get_resource_filesystem().update_file(copy)
	else:
		_check.call(config.get(&"preload_margin") == 14.5, "reopened stream config on " + example)


func _select(node: Node) -> void:
	EditorInterface.edit_node(node)
	await _frames.call(5)
	_check.call(EditorInterface.get_inspector().get_edited_object() == node, "inspect " + node.name)


func _rows(subject: Object) -> Dictionary:
	var rows := {}
	for row: EditorProperty in EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false):
		if row.get_edited_object() == subject:
			rows[row.get_edited_property()] = row
	return rows


func _fields(subject: Object, visible: Array, hidden: Array) -> void:
	var rows := _rows(subject)
	for field in visible:
		_check.call(rows.has(field), "missing Inspector field " + field)
	for field in hidden:
		_check.call(not rows.has(field), "inactive Inspector field " + field)


func _edit(subject: Object, field: StringName, value: Variant) -> void:
	var row := _rows(subject).get(field) as EditorProperty
	if _check.call(row != null, "edit " + field):
		row.emit_changed(field, value)
		await _frames.call(4)
		_check.call(subject.get(field) == value, "Inspector applied " + field)
