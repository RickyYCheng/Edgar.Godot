# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Exercise the actual Inspector in a disposable project, including a fresh editor process.

const _FogSync := preload("res://examples/shared/network/fog/fog_sync.gd")
const SCENE := "res://inspector_modes.tscn"
const CELL_PRESET := "res://cell_sight.tres"
const Source := EdgarLoadableRenderer2D.StreamMode
const Clock := EdgarLoadableRenderer2D.UnloadClock
const Timing := _FogSync.Timing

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
	await _check_template_subscriptions(root)
	await _check_sight(root.get_node("Fog"), create)
	await _check_custom(root.get_node("Custom"), create)
	await _check_stream(root.get_node("Stream"), create)
	await _check_schedule(root.get_node("Sync"), create)
	if create:
		# A headless editor can save scenes without capturing a viewport thumbnail.
		var original := FileAccess.get_file_as_bytes(SCENE)
		EditorInterface.save_scene_as(SCENE, false)
		_check.call(FileAccess.get_file_as_bytes(SCENE) != original, "save mode and resource edits")
	await _check_stream_config("res://examples/streaming/room_by_room.tscn", create)
	await _check_stream_config("res://examples/multiplayer/two_wicks.tscn", create)
	EditorInterface.inspect_object(null)


func _make_scene() -> bool:
	if not _check.call(not FileAccess.file_exists(SCENE), "unused scene path"):
		return false
	var root := Node2D.new()
	root.name = "Modes"
	var view := EdgarFogOfWar2D.new()
	var custom := EdgarFogOfWar2D.new()
	var stream := EdgarLoadableRenderer2D.new()
	var sync := _FogSync.new()
	var walls := TileMapLayer.new()
	var eye := Node2D.new()
	for child: Node in [view, custom, stream, sync, walls, eye]:
		root.add_child(child)
		child.owner = root
	view.name = "Fog"
	custom.name = "Custom"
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
	var walls := [&"blocker_layer", &"blocker_property"]
	var cells := [&"vision_radius", &"blocker_refresh_interval"]
	var radius := [&"brush_radius", &"sweep_limit"]
	await _select(view)
	_fields(view, [&"observer", &"reveal_config"], cells + radius)
	if create:
		_fields(view, walls, [])
		var sight := view.reveal_config as EdgarFogCellSightConfig2D
		if not _check.call(sight != null, "default cell sight"):
			return
		await _inspect_config(sight)
		_fields(sight, cells, radius + walls)
		await _edit(sight, &"vision_radius", 17)
		if not _check.call(not FileAccess.file_exists(CELL_PRESET) and ResourceSaver.save(sight, CELL_PRESET) == OK,
				"save reusable sight preset"):
			return
		EditorInterface.get_resource_filesystem().update_file(CELL_PRESET)
		await _select(view)
		var template := EdgarFogRadiusConfig2D.new()
		template.brush_radius = 20.0
		await _choose_reveal(view, template)
		var assigned := view.reveal_config as EdgarFogRadiusConfig2D
		# Godot gives a built-in resource its own copy in the edited scene.
		_check.call(assigned and assigned.resource_path.begins_with(SCENE + "::")
				and assigned.brush_radius == 20.0, "embedded radius assigned with its settings")
	_fields(view, [&"reveal_config"], walls)
	var disk := view.reveal_config as EdgarFogRadiusConfig2D
	if not _check.call(disk != null, "radius config assigned"):
		return
	_check_preview(view)
	await _inspect_config(disk)
	_fields(disk, radius, cells + walls)
	if create:
		await _edit(disk, &"brush_radius", 33.5)
		await _edit(disk, &"sweep_limit", 48.0)
	else:
		_check.call(disk.brush_radius == 33.5 and disk.sweep_limit == 48.0, "embedded radius restored")
		await _select(view)
		var preset := load(CELL_PRESET) as EdgarFogCellSightConfig2D
		if not _check.call(preset and preset.vision_radius == 17, "reusable sight preset restored"):
			return
		await _choose_reveal(view, preset)
		_check.call(view.reveal_config == preset, "link to the project sight preset")
		_fields(view, walls, [])
		_check.call(view.blocker_layer == view.get_node("../Walls"), "hidden wall layer restored")
		_check_preview(view)


func _check_preview(view: EdgarFogOfWar2D) -> void:
	view.refog_all()
	view.refresh_observer()
	var cell := view.global_to_grid(view.observer.global_position)
	_check.call(view.field.state_at(cell) == EdgarFogGrid.State.VISIBLE, "manual reveal in the editor")
	_check.call(not view.is_processing(), "no automatic reveals in the editor")


func _check_custom(view: EdgarFogOfWar2D, create: bool) -> void:
	await _select(view)
	if create:
		await _choose_reveal(view, ContractBeamConfig2D.new())
	_fields(view, [&"blocker_layer", &"blocker_property"], [])
	var config := view.reveal_config as ContractBeamConfig2D
	if not _check.call(config != null, "consumer config from the project"):
		return
	await _inspect_config(config)
	_fields(config, [&"reach"], [&"vision_radius", &"brush_radius", &"sweep_limit"])
	if create:
		await _edit(config, &"reach", 6)
	else:
		_check.call(config.reach == 6, "consumer config restored")


func _choose_reveal(view: EdgarFogOfWar2D, config: EdgarFogRevealConfig2D) -> void:
	var row := _rows(view).get(&"reveal_config") as EditorProperty
	if not _check.call(row != null, "select a reveal config"):
		return
	var pickers := row.find_children("*", "EditorResourcePicker", true, false)
	if not _check.call(not pickers.is_empty(), "reveal resource picker"):
		return
	var picker := pickers[0] as EditorResourcePicker
	_check.call(picker.base_type == "EdgarFogRevealConfig2D", "typed reveal picker")
	var allowed := picker.get_allowed_types()
	for type in ["EdgarFogCellSightConfig2D", "EdgarFogRadiusConfig2D", "ContractBeamConfig2D"]:
		_check.call(type in allowed, "select " + type)
	picker.resource_changed.emit(config)
	await _frames.call(4)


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


func _check_schedule(sync: _FogSync, create: bool) -> void:
	await _select(sync)
	_check.call(sync.timing == (Timing.ON_CHANGE if create else Timing.MANUAL), "initial schedule")
	_fields(sync, [&"timing", &"data_format"], [&"interval"])
	await _edit(sync, &"timing", Timing.INTERVAL)
	if create:
		await _edit(sync, &"interval", 1.75)
		await _edit(sync, &"timing", Timing.MANUAL)
		_fields(sync, [&"timing"], [&"interval"])
	else:
		_fields(sync, [&"interval"], [])
		_check.call(sync.interval == 1.75, "hidden interval restored")
	_check.call(not sync.is_processing(), "no network clock in editor")
	var data_format := sync.data_format
	await _inspect_config(data_format)
	_fields(data_format, [&"include_visibility", &"compress"], [])
	if create:
		await _edit(data_format, &"include_visibility", false)
		await _edit(data_format, &"compress", false)
	else:
		_check.call(not data_format.include_visibility and not data_format.compress, "data format restored")
	await _select(sync)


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
	await _inspect_config(config)
	_fields(config, [&"preload_margin", &"unload_margin", &"room_hops", &"include_viewport"], [])
	if create:
		await _edit(config, &"preload_margin", 14.5)
		EditorInterface.save_scene_as(copy, false)
		EditorInterface.get_resource_filesystem().update_file(copy)
	else:
		_check.call(config.get(&"preload_margin") == 14.5, "reopened stream config on " + example)


func _inspect_config(config: Resource) -> void:
	EditorInterface.edit_resource(config)
	await _frames.call(5)
	_check.call(EditorInterface.get_inspector().get_edited_object() == config, "inspect resource")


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


class _CustomDoor extends EdgarDoor2D:
	func _init() -> void: pass


class _CustomBoundary extends EdgarBoundary2D:
	func _init() -> void: pass


class _CustomAnchor extends EdgarAnchor2D:
	func _enter_tree() -> void: pass
	func _exit_tree() -> void: pass


func _check_template_subscriptions(root: Node) -> void:
	const DOOR := "Edgar/editor_colors/door"
	const FILL := "Edgar/editor_colors/boundary_fill"
	var original_door: Color = ProjectSettings.get_setting(DOOR)
	var original_fill: Color = ProjectSettings.get_setting(FILL)
	var group := Node2D.new()
	var door := _CustomDoor.new()
	var boundary := _CustomBoundary.new()
	var anchor := _CustomAnchor.new()
	group.add_child(door)
	group.add_child(boundary)
	group.add_child(anchor)
	root.add_child(group)
	_check.call(ProjectSettings.settings_changed.is_connected(anchor.queue_redraw), "anchor guide subscribes")
	ProjectSettings.set_setting(DOOR, Color.AQUA)
	ProjectSettings.set_setting(FILL, Color.CORAL)
	await _frames.call(2)
	_check.call(door.default_color == Color.AQUA and boundary.color == Color.CORAL, "custom guide colors")
	root.remove_child(group)
	_check.call(not ProjectSettings.settings_changed.is_connected(anchor.queue_redraw), "anchor guide disconnects")
	ProjectSettings.set_setting(DOOR, original_door)
	ProjectSettings.set_setting(FILL, original_fill)
	await _frames.call(2)
	_check.call(door.default_color == Color.AQUA and boundary.color == Color.CORAL, "detached guide colors")
	root.add_child(group)
	_check.call(door.default_color == original_door and boundary.color == original_fill, "guide colors after reentry")
	group.free()
