# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarLoadableRenderer2D
extends EdgarRenderer2D
## Keep the generated layout while releasing an entire scene and its layers.
## Manual mode loads on render. Automatic modes evaluate wants_content at runtime.

const Palette := preload("../../internal/colors.gd")
const StreamQuery := preload("internal/stream_query.gd")
const _LAYER_ERROR := "Expected unique TileMapLayer nodes owned by the payload."

enum _Transition { IDLE, MOUNTING, CANCELLED, RELEASING }

enum StreamMode { MANUAL, TARGET, VIEWPORT }
enum Interest { TARGET = 1, REGION = 2, VIEWPORT = 4, AREA = 8, MANUAL = 16 }
enum UnloadClock { GAME, REAL_TIME, MANUAL }

signal content_loaded(payload: Node)
## Save local state while the renderer still owns the payload and its layers.
## External removal bypasses this hook. Use content_unloaded for cleanup.
signal content_unloading(payload: Node)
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
		# A stationary occupant won't generate a second Area2D entry.
		if payload_scene and is_inside_tree() and is_instance_valid(activation_area):
			_area_changed()
		update_configuration_warnings()
@export var payload_name := "Payload"
@export_group("Streaming")
@export var stream_mode := StreamMode.MANUAL:
	set(value):
		if stream_mode == value:
			return
		_set_manual_hits(0)
		stream_mode = value
		notify_property_list_changed()
		_update_processing()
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
## Extra reach for player points, or for the camera in Viewport mode.
## Additional volumes and the optional viewport already define their own extent.
@export_range(0, 4096, 1, "or_greater", "suffix:px") var preload_margin := 64.0
## Extra distance required to unload, to avoid flicker at a chunk boundary.
@export_range(0, 4096, 1, "or_greater", "suffix:px") var unload_margin := 128.0

## Protect the camera frame independently of player distance.
@export var include_viewport := false:
	set(value):
		if include_viewport == value:
			return
		include_viewport = value
		if stream_mode != StreamMode.VIEWPORT:
			_check_sources_changed()
			update_configuration_warnings()
## A persistent trigger outside the payload. Compose collision shapes or
## polygons on the Area2D. Its mask selects bodies and other areas.
@export var activation_area: Area2D:
	set(value):
		if is_inside_tree():
			_watch_area(false)
		activation_area = value
		update_configuration_warnings()
		if is_inside_tree() and not _exiting_tree:
			_watch_area(true)
			_area_changed()
## Seconds without interest before release. Explicit unload_content() stays immediate.
@export_range(0, 300, 0.1, "or_greater", "suffix:s") var unload_delay := 0.0:
	set(value):
		var delayed := unload_delay > 0.0
		unload_delay = maxf(value, 0.0) if is_finite(value) else 0.0
		if delayed != (unload_delay > 0.0):
			notify_property_list_changed()
		_update_processing()
## Game time follows pause and time scale. Real time includes pauses on resume.
## Manual uses only calls to advance_unload(), e.g. a server simulation step.
@export var unload_clock := UnloadClock.GAME:
	set(value):
		if unload_clock == value:
			return
		if _waiting:
			_elapsed = _elapsed_seconds()
			_started = Time.get_ticks_usec()
		unload_clock = value
		_update_processing()

## Optional (chunk, hits: int) -> bool. Use the Interest flags in both
## automatic and manual modes. Assign a shared function or override accepts_interest.
var interest_policy: Callable

var unload_pending: bool:
	get: return _waiting
var unload_remaining: float:
	get: return maxf(0.0, unload_delay - _elapsed_seconds()) if _waiting else 0.0

var payload: Node:
	get: return _payload if is_instance_valid(_payload) else null

var _payload: Node
var _owned_layers: Array[TileMapLayer] = []
var _failed := false
var _transition := _Transition.IDLE
var _activation_hits := 0
var _retention_hits := 0
var _area_dirty := false
var _area_hit := false
var _waiting := false
var _elapsed := 0.0
var _started := 0


func _validate_property(property: Dictionary) -> void:
	match property.name:
		&"target", &"targets":
			if stream_mode != StreamMode.TARGET:
				property.usage &= ~PROPERTY_USAGE_EDITOR
		&"include_viewport":
			if stream_mode == StreamMode.VIEWPORT:
				property.usage &= ~PROPERTY_USAGE_EDITOR
		&"unload_clock":
			if unload_delay <= 0.0:
				property.usage &= ~PROPERTY_USAGE_EDITOR


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			if Engine.is_editor_hint():
				ProjectSettings.settings_changed.connect(queue_redraw)
			if is_instance_valid(activation_area):
				_watch_area(true)
				_area_changed()
			_update_processing()
		NOTIFICATION_READY:
			_update_processing()
		NOTIFICATION_EXIT_TREE, NOTIFICATION_PREDELETE:
			# Exit notifications run from the derived script to the base.
			_exiting_tree = true
			if ProjectSettings.settings_changed.is_connected(queue_redraw):
				ProjectSettings.settings_changed.disconnect(queue_redraw)
			_watch_area(false)
			_area_dirty = false
			_area_hit = false
			set_process(false)
			unload_content()
		NOTIFICATION_CHILD_ORDER_CHANGED:
			if _transition == _Transition.IDLE and payload and payload.get_parent() != self:
				unload_content()


func _generate_on_ready() -> void:
	if _automatic():
		generate_layout()
	else:
		super()


func _draw() -> void:
	if Engine.is_editor_hint() and stream_mode != StreamMode.MANUAL:
		draw_rect(bounds, Palette.color(&"stream_bounds"), false, 2)
		draw_rect(bounds.grow(preload_margin), Palette.color(&"stream_preload"), false)
		draw_rect(bounds.grow(preload_margin + unload_margin), Palette.color(&"stream_buffer"), false)


func _tracks_motion() -> bool:
	return stream_mode != StreamMode.MANUAL or include_viewport


func _automatic() -> bool:
	return _tracks_motion() or is_instance_valid(activation_area)


func _watch_area(enabled: bool) -> void:
	if Engine.is_editor_hint() or not is_instance_valid(activation_area):
		return
	var area := activation_area
	for event: Signal in [area.body_entered, area.body_exited, area.area_entered, area.area_exited,
			area.tree_entered, area.tree_exiting]:
		if enabled and not event.is_connected(_area_changed):
			event.connect(_area_changed)
		elif not enabled and event.is_connected(_area_changed):
			event.disconnect(_area_changed)


# A physics step can report several exits and entries. Read the final overlap
# once, after the physics server has finished flushing queries.
func _area_changed(_other: Node = null) -> void:
	if _area_dirty or _exiting_tree or Engine.is_editor_hint():
		return
	_area_dirty = true
	_apply_area_change.call_deferred()


func _apply_area_change() -> void:
	if not _area_dirty or not is_inside_tree() or is_queued_for_deletion():
		return
	_area_dirty = false
	_sample_area()
	if not _failed:
		refresh_streaming()


func _sample_area() -> void:
	_area_hit = is_instance_valid(activation_area) and activation_area.is_inside_tree() \
			and not activation_area.is_queued_for_deletion() and activation_area.monitoring \
			and (activation_area.get_overlapping_bodies().any(_still_present) \
			or activation_area.get_overlapping_areas().any(_still_present))


# The physics overlap count can lag a peer's removal by one tick.
static func _still_present(other: Node) -> bool:
	return is_instance_valid(other) and other.is_inside_tree() and not other.is_queued_for_deletion()


func _check_sources_changed() -> void:
	# Recheck the previous sample once when the final automatic source is removed.
	if not _exiting_tree and is_loaded() and not Engine.is_editor_hint():
		set_process(true)
	else:
		_update_processing()


func _update_processing() -> void:
	set_process(not _exiting_tree and not Engine.is_editor_hint() \
			and (_tracks_motion() or (_waiting and unload_clock != UnloadClock.MANUAL)))


func _process(delta: float) -> void:
	var counting := _waiting
	if not _failed:
		refresh_streaming()
	if counting and _waiting and unload_clock != UnloadClock.MANUAL:
		_tick(delta)
	if not _tracks_motion():
		_update_processing()


func interest_area() -> Rect2:
	var margin := maxf(preload_margin, 0.0)
	if is_loaded():
		margin += maxf(unload_margin, 0.0)
	return bounds.grow(margin)


func _extra_hits(area: Rect2) -> int:
	var hits := 0
	if (stream_mode == StreamMode.VIEWPORT or include_viewport) and is_inside_tree():
		var camera_area := area
		if stream_mode != StreamMode.VIEWPORT:
			camera_area = bounds.grow(maxf(unload_margin, 0.0)) if is_loaded() else bounds
		if StreamQuery.intersects(camera_area, get_global_transform_with_canvas(), get_viewport_rect()):
			hits |= Interest.VIEWPORT
	if _area_dirty:
		_sample_area()
	if _area_hit:
		hits |= Interest.AREA
	return hits


## Override to combine checks or consult game state, such as a quest or room graph.
func accepts_interest(hits: int) -> bool:
	if interest_policy.is_valid():
		return interest_policy.call(self, hits)
	return hits != 0


## Override for an entirely different automatic policy.
func wants_content() -> bool:
	var area := interest_area()
	var hits := _extra_hits(area)
	if stream_mode == StreamMode.TARGET:
		var primary := target if is_instance_valid(target) else null
		if StreamQuery.contains_target(global_transform, area, primary, targets):
			hits |= Interest.TARGET
	elif stream_mode == StreamMode.MANUAL:
		hits |= _retention_hits if is_loaded() else _activation_hits
	return accepts_interest(hits)


func _set_manual_hits(hits: int) -> void:
	_activation_hits = hits
	_retention_hits = hits


func _sample_hits(inner: Rect2, outer: Rect2, positions: PackedVector2Array, regions: Array[Rect2]) -> void:
	_set_manual_hits(0)
	if positions.is_empty() and regions.is_empty():
		return
	var basis := global_transform
	if not StreamQuery.is_invertible(basis):
		return
	var inverse := basis.affine_inverse()
	for point in positions:
		var local := inverse * point
		if outer.has_point(local) and local.is_finite():
			_retention_hits |= Interest.TARGET
			if inner.has_point(local):
				_activation_hits |= Interest.TARGET
				break
	if not regions.is_empty():
		# Explicit world regions already describe their full coverage.
		var hit := StreamQuery.classify_regions(basis, inverse, regions, bounds, maxf(0.0, unload_margin))
		if hit != StreamQuery.Contact.NONE:
			_retention_hits |= Interest.REGION
		if hit == StreamQuery.Contact.INSIDE:
			_activation_hits |= Interest.REGION


## Global points and rectangles are a complete sample for this simulation step.
## The last sample stays valid between steps while camera and trigger checks run.
func refresh_for_positions(positions: PackedVector2Array, regions: Array[Rect2] = []) -> void:
	var area := interest_area()
	var loaded := is_loaded()
	# Camera and trigger changes can load or release the room between samples.
	# Keep both thresholds without storing or rescanning the observer arrays.
	var margin := maxf(unload_margin, 0.0)
	var outer := area if loaded else area.grow(margin)
	var inner := area.grow(-margin) if loaded else area
	_sample_hits(inner, outer, positions, regions)
	var hits := _retention_hits if loaded else _activation_hits
	_set_active(accepts_interest(hits | _extra_hits(area)))


## Also retries a failed automatic load after the caller repairs the configuration.
func refresh_streaming() -> void:
	_set_active(wants_content())


func _set_active(active: bool) -> void:
	if active:
		_cancel_unload()
		if not is_loaded() and _mount_content() and not layout.is_empty():
			render()
	elif not is_loaded():
		if not _owned_layers.is_empty():
			_release_payload()
	else:
		if unload_delay <= 0.0:
			_release_payload()
		elif not _waiting:
			_waiting = true
			_started = Time.get_ticks_usec()
			_elapsed = 0.0
			_update_processing()
		elif unload_remaining <= 0.0:
			_release_payload()


func _elapsed_seconds() -> float:
	if unload_clock == UnloadClock.REAL_TIME:
		return _elapsed + (Time.get_ticks_usec() - _started) / 1000000.0
	return _elapsed


## Supply elapsed simulation seconds, never a timestamp. Repeated position
## refreshes and render frames do not advance a manual deadline.
func advance_unload(delta: float) -> void:
	if _waiting and unload_clock == UnloadClock.MANUAL and is_finite(delta) and delta >= 0:
		if _automatic():
			refresh_streaming()
		if _waiting:
			_tick(delta)


func _tick(delta: float) -> void:
	if unload_clock != UnloadClock.REAL_TIME:
		_elapsed += delta
	if unload_remaining <= 0.0000001:
		_release_payload()


func _cancel_unload() -> void:
	if _waiting:
		_waiting = false
		_update_processing()


func is_loaded() -> bool:
	if not is_instance_valid(_payload) or _payload.get_parent() != self or _payload.is_queued_for_deletion():
		return false
	for layer in _owned_layers:
		if not is_instance_valid(layer) or layer.is_queued_for_deletion() \
				or (layer != _payload and not _payload.is_ancestor_of(layer)):
			return false
	return true


# Reparenting a layer within this payload also exits the tree. Wait until
# the move finishes before releasing the rest of an incomplete payload.
func _check_layers() -> void:
	if _transition == _Transition.IDLE and payload and not is_loaded():
		unload_content()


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
	_cancel_unload()
	return _mount_content(true)


func _mount_content(manual := false) -> bool:
	if _transition != _Transition.IDLE or _exiting_tree or is_queued_for_deletion():
		return false
	if is_loaded():
		if manual and stream_mode == StreamMode.MANUAL:
			_set_manual_hits(Interest.MANUAL)
		return true
	var scene := payload_scene
	_unmount_content()
	# A release listener may have taken over the next mount.
	if is_loaded() or scene != payload_scene or _exiting_tree or is_queued_for_deletion():
		return false
	if not payload_scene or not payload_scene.can_instantiate():
		return _fail("Assign a non-empty payload scene.")
	_transition = _Transition.MOUNTING
	var error := _attach_payload()
	var cancelled := _transition == _Transition.CANCELLED
	_transition = _Transition.IDLE
	if cancelled:
		return false
	if not error.is_empty():
		return _fail(error)
	_failed = false
	# A listener may refresh interest immediately or supply a newer sample.
	if manual and stream_mode == StreamMode.MANUAL:
		_set_manual_hits(Interest.MANUAL)
	var mounted := payload
	content_loaded.emit(mounted)
	return is_loaded() and payload == mounted


# During add_child() the payload may request removal in _ready(), change the
# scene, or remove a selected layer. Publish only after initialization settles.
func _attach_payload() -> String:
	var instance := payload_scene.instantiate()
	if not instance:
		return "Could not instantiate payload."
	var layers := collect_layers(instance)
	if not is_instance_valid(instance) or instance.get_parent() or instance.is_queued_for_deletion():
		return "Payload removed or claimed while collecting layers."
	if _transition == _Transition.CANCELLED or not _valid_layers(instance, layers):
		instance.free()
		return _LAYER_ERROR
	# A root layer must still read its original source after a mount rename.
	if instance is TileMapLayer and not instance.has_meta("tiled_layer"):
		instance.set_meta("tiled_layer", String(instance.name))
	var clean_name := payload_name.strip_edges().validate_node_name()
	if not clean_name.is_empty():
		instance.name = clean_name
	add_child(instance, true)
	if not is_instance_valid(instance) or instance.get_parent() != self:
		return "Payload detached during initialization."
	if _transition == _Transition.CANCELLED or instance.is_queued_for_deletion() \
			or is_queued_for_deletion() or not _valid_layers(instance, layers):
		_detach_payload(instance)
		return "Payload or selected layers were removed during initialization."
	_payload = instance
	_owned_layers.assign(layers)
	for layer in _owned_layers:
		if layer != instance:
			layer.tree_exited.connect(_check_layers, CONNECT_DEFERRED)
	tile_map_layers = tile_map_layers.filter(is_instance_valid)
	tile_map_layers.append_array(_owned_layers)
	return ""


static func _valid_layers(root: Node, layers: Array[TileMapLayer]) -> bool:
	if layers.is_empty():
		return false
	var seen := {}
	for layer in layers:
		if not is_instance_valid(layer) or layer.is_queued_for_deletion() or seen.has(layer) \
				or (layer != root and not root.is_ancestor_of(layer)):
			return false
		seen[layer] = true
	return true


func _fail(reason: String) -> bool:
	_failed = true
	if load_failed.has_connections():
		load_failed.emit(reason)
	else:
		push_warning("Edgar: " + reason)
	return false


func unload_content() -> void:
	if _transition == _Transition.RELEASING:
		return
	_set_manual_hits(0)
	if _transition == _Transition.MOUNTING:
		_transition = _Transition.CANCELLED
		return
	_release_payload()


# Policy-driven eviction preserves the last simulation sample for re-entry.
func _release_payload() -> void:
	_cancel_unload()
	_unmount_content()


func _unmount_content() -> void:
	if _transition != _Transition.IDLE or (_owned_layers.is_empty() and not payload):
		return
	_transition = _Transition.RELEASING
	var instance := payload
	for layer in _owned_layers:
		if is_instance_valid(layer) and layer.tree_exited.is_connected(_check_layers):
			layer.tree_exited.disconnect(_check_layers)
	if is_loaded():
		content_unloading.emit(instance)
	_payload = null
	# A listener can take or free the scene. Erasing a freed object by value
	# fails Godot's typed-array validation, so remove stale entries by index.
	for i in range(tile_map_layers.size() - 1, -1, -1):
		var layer := tile_map_layers[i]
		if not is_instance_valid(layer) or layer in _owned_layers:
			tile_map_layers.remove_at(i)
	_owned_layers.clear()
	_release_translations()
	if is_instance_valid(instance) and instance.get_parent() == self:
		_detach_payload(instance)
	_transition = _Transition.IDLE
	content_unloaded.emit()


func _detach_payload(instance: Node) -> void:
	remove_child(instance)
	if is_instance_valid(instance) and not instance.get_parent():
		instance.queue_free()


func render() -> bool:
	if _plan or _transition != _Transition.IDLE:
		return false
	if not is_loaded():
		var requested := layout
		if not load_content() or not is_same(requested, layout):
			return false
	return super()


func _can_paint(target_layer: RenderPlan.Target) -> bool:
	return is_loaded() and super(target_layer)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not payload_scene:
		warnings.append("Assign a payload scene containing at least one TileMapLayer.")
	if stream_mode == StreamMode.TARGET and not is_instance_valid(target) and not targets.any(is_instance_valid) \
			and not include_viewport and not is_instance_valid(activation_area) and not interest_policy.is_valid():
		warnings.append("Assign at least one target that should activate this chunk.")
	return warnings
