# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name LoadableEdgarRenderer2D
extends EdgarRenderer2D
## Keep the generated layout while releasing an entire scene and its layers.
## Manual mode loads on render. Automatic modes evaluate wants_content at runtime.

enum StreamMode { MANUAL, TARGET, VIEWPORT }

signal content_loaded(payload: Node)
signal content_unloaded
signal load_failed(reason: String)

@export_group("Payload")
@export var payload_scene: PackedScene:
	set(value):
		if payload_scene == value:
			return
		payload_scene = value
		_failed = false
		# An unload listener may immediately mount the replacement.
		unload_content()
		update_configuration_warnings()
@export var payload_name := "Payload"
@export_group("Streaming")
@export var stream_mode := StreamMode.MANUAL:
	set(value):
		stream_mode = value
		set_process(not Engine.is_editor_hint() and stream_mode != StreamMode.MANUAL)
		queue_redraw()
		update_configuration_warnings()
@export var target: Node2D:
	set(value):
		target = value
		update_configuration_warnings()
## In target mode any of these observers can keep a chunk active. A server
## can include all players while each client includes just its own avatars.
@export var targets: Array[Node2D] = []:
	set(value):
		targets = value
		update_configuration_warnings()
## Local-space rectangle covered by this chunk.
@export var bounds := Rect2(-256, -256, 512, 512):
	set(value):
		bounds = value.abs()
		queue_redraw()
@export_range(0, 4096, 1, "or_greater", "suffix:px") var preload_margin := 64.0
## Extra distance required to unload, to avoid flicker at a chunk boundary.
@export_range(0, 4096, 1, "or_greater", "suffix:px") var unload_margin := 128.0

var payload: Node:
	get: return _payload if is_instance_valid(_payload) else null

var _payload: Node
var _owned_layers: Array[TileMapLayer] = []
var _failed := false
var _changing := false
var _exiting := false


func _enter_tree() -> void:
	_exiting = false
	super()
	set_process(not Engine.is_editor_hint() and stream_mode != StreamMode.MANUAL)


func _ready() -> void:
	if stream_mode == StreamMode.MANUAL:
		super()
	elif not Engine.is_editor_hint() and generate_on_ready:
		generate_layout()


func _exit_tree() -> void:
	_exiting = true
	unload_content()
	super()


func _notification(what: int) -> void:
	# External removal (including free) also invalidates our layer references.
	if what == NOTIFICATION_CHILD_ORDER_CHANGED and not _changing and payload and payload.get_parent() != self:
		unload_content()


func _draw() -> void:
	if Engine.is_editor_hint() and stream_mode != StreamMode.MANUAL:
		draw_rect(bounds, Color("69e3bf"), false, 2)
		draw_rect(bounds.grow(preload_margin), Color("69e3bf88"), false)
		draw_rect(bounds.grow(preload_margin + unload_margin), Color("ffc15c88"), false)


func _process(_delta: float) -> void:
	if not _failed:
		refresh_streaming()


func interest_area() -> Rect2:
	var margin := maxf(preload_margin, 0.0)
	if is_loaded():
		margin += maxf(unload_margin, 0.0)
	return bounds.grow(margin)


func _inside(observer: Node2D, area: Rect2) -> bool:
	return observer.is_inside_tree() \
		and not observer.is_queued_for_deletion() and area.has_point(to_local(observer.global_position))


## Override for an alternate streaming policy, e.g. room adjacency.
func wants_content() -> bool:
	var area := interest_area()
	match stream_mode:
		StreamMode.TARGET:
			if is_instance_valid(target) and _inside(target, area):
				return true
			for observer in targets:
				if is_instance_valid(observer) and _inside(observer, area):
					return true
			return false
		StreamMode.VIEWPORT:
			return is_inside_tree() and (get_global_transform_with_canvas() * area).intersects(get_viewport_rect())
	return is_loaded()


## Call in manual mode with the latest global positions in your simulation.
## An empty set releases the chunk. No avatar nodes or network peer required.
func refresh_for_positions(positions: PackedVector2Array) -> void:
	var area := interest_area()
	for point in positions:
		if point.is_finite() and area.has_point(to_local(point)):
			_set_active(true)
			return
	_set_active(false)


## Also retries a failed automatic load after the caller repairs the configuration.
func refresh_streaming() -> void:
	_set_active(wants_content())


func _set_active(active: bool) -> void:
	if active:
		if not is_loaded() and load_content() and not layout.is_empty():
			render()
	else:
		unload_content()


func is_loaded() -> bool:
	return payload != null and payload.get_parent() == self and not payload.is_queued_for_deletion()


## Explicit paths select a subset. Without metadata, discover nested layers.
## Override to supply a different mapping without changing the lifecycle.
func collect_layers(root: Node) -> Array[TileMapLayer]:
	var result: Array[TileMapLayer] = []
	if not root.has_meta("tile_map_layers"):
		if root is TileMapLayer:
			result.append(root)
		result.append_array(root.find_children("*", "TileMapLayer", true, false))
		return result
	var paths: Variant = root.get_meta("tile_map_layers")
	if not paths is Array:
		return []
	for path in paths:
		if not path is NodePath or path.is_empty() or path.is_absolute() or path.get_subname_count() != 0:
			return []
		var layer := root.get_node_or_null(path) as TileMapLayer
		if not layer or (layer != root and not root.is_ancestor_of(layer)) or layer in result:
			return []
		result.append(layer)
	return result


func load_content() -> bool:
	if _changing or _exiting:
		return false
	if is_loaded():
		return true
	unload_content()
	if is_loaded():
		return true
	if not payload_scene or not payload_scene.can_instantiate():
		return _fail("Assign a non-empty payload scene.")
	var instance := payload_scene.instantiate()
	if not instance:
		return _fail("Could not instantiate payload.")
	var layers := collect_layers(instance)
	if layers.is_empty():
		instance.free()
		return _fail("Expected TileMapLayer descendants or unique, relative tile_map_layers paths.")
	_changing = true
	# Mount names (including names assigned by add_child on collision) must
	# not change which source layer a root TileMapLayer reads.
	if instance is TileMapLayer and not instance.has_meta("tiled_layer"):
		instance.set_meta("tiled_layer", String(instance.name))
	var clean_name := payload_name.strip_edges().validate_node_name()
	if not clean_name.is_empty():
		instance.name = clean_name
	_payload = instance
	_owned_layers = layers
	tile_map_layers = tile_map_layers.filter(is_instance_valid)
	tile_map_layers.append_array(layers)
	add_child(instance, true)
	_changing = false
	if not is_loaded():
		unload_content()
		return _fail("Payload detached during initialization.")
	_failed = false
	content_loaded.emit(instance)
	return is_loaded()


func _fail(reason: String) -> bool:
	_failed = true
	load_failed.emit(reason)
	if not load_failed.has_connections():
		push_warning("Edgar: " + reason)
	return false


func unload_content() -> void:
	if _changing or (_owned_layers.is_empty() and not payload):
		return
	_changing = true
	var instance := payload
	_payload = null
	for layer in _owned_layers:
		tile_map_layers.erase(layer)
	_owned_layers.clear()
	if instance and instance.get_parent() == self:
		remove_child(instance)
		instance.queue_free()
	_changing = false
	content_unloaded.emit()


func render() -> void:
	if load_content():
		super()
	else:
		_render_succeeded = false


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not payload_scene:
		warnings.append("Assign a payload scene containing at least one TileMapLayer.")
	if stream_mode == StreamMode.TARGET and not is_instance_valid(target) and not targets.any(is_instance_valid):
		warnings.append("Assign at least one target that should activate this chunk.")
	return warnings
