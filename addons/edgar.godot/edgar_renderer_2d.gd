# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool @icon("res://addons/edgar.godot/icons/edgar_renderer_2d.svg")
class_name EdgarRenderer2D
extends Node2D

const RenderPlan := preload("renderers/render_plan.gd")
const SceneTemplate := preload("proxy/scene_template.gd")

enum AnchorOffsetMode {
	OFFSET_CELL_COORD,
	OFFSET_TILEMAP,
}

signal post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, tiled_layer: String)
## data stores coordinates relative to the tile_map_layer instead of world position.
signal marker_post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, marker: Node, data: Variant)
signal custom_post_process(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer, layer: Node)
signal clear_tiles(renderer: EdgarRenderer2D, tile_map_layer: TileMapLayer)

## Emitted once per successful generation, before any rendering.
signal layout_generated(result: Dictionary)
## Emitted after copying a room. The placement maps source coordinates to layer cells.
signal room_rendered(layer: TileMapLayer, room: Dictionary, placement: EdgarRoomTransform2D)
signal render_completed
signal render_failed(reason: String)

var generator: EdgarGodotGenerator:
	set(value):
		if value == generator:
			return
		var old := generator
		_request_invalid = true
		generator = value
		_pending_seed = false
		if old:
			old.cancel_generation()


# A generation_finished listener may invalidate this request or start a newer one
# before the generator returns control to the renderer.
var _request_id := 0
var _request_invalid := false
var _pending_seed := false
var _publishing := false
var _exiting_tree := false
var _translated_layers: Dictionary[int, Vector2] = {}
var _pending_origins: Dictionary[NodePath, Vector2] = {}
var _plan: RenderPlan

@export_tool_button("Generate Layout") var _generate_layout_btn : Callable = generate_layout
@export_tool_button("Rerender Layout") var _renderer_layout_btn : Callable = render
## At runtime generate a fresh layout and draw it when entering the scene.
## Streaming renderers generate at startup and wait for activation to draw.
@export var generate_on_ready := false
@export var anchor_offset_mode: AnchorOffsetMode = AnchorOffsetMode.OFFSET_CELL_COORD
# A saved TileMapLayer already includes the anchor translation. Godot restores
# stored values first, then resolves the exported array of node references.
@export_storage var _layer_origins: Dictionary[NodePath, Vector2]:
	get: return _origin_paths()
	set(value): _pending_origins = value

@export var tile_map_layers: Array[TileMapLayer] = []:
	set(value):
		tile_map_layers = value
		_release_translations()
		if not _pending_origins.is_empty():
			for path in _pending_origins:
				var layer := get_node_or_null(path) as TileMapLayer
				if layer and layer in tile_map_layers:
					_remember_origin(layer, _pending_origins[path])
			_pending_origins = {}
@export var level: EdgarGraphResource:
	get: return level
	set(v):
		# Disconnect from old resource
		if level and level.changed.is_connected(_on_level_changed):
			level.changed.disconnect(_on_level_changed)

		if not v:
			level = null
			generator = null
			return

		if EdgarGodotGenerator.resource_valid(v):
			level = v
			_on_level_changed()
			# An inherited scene may rebind its script while restoring the level.
			if level == v and not level.changed.is_connected(_on_level_changed):
				level.changed.connect(_on_level_changed)
		else:
			level = null
			generator = null
			push_error("[EdgarGodot] Invalid level resource provided.")
@export var layout: Dictionary
@export var seed: int:
	set(sd):
		seed = sd
		if generator:
			_pending_seed = true
			cancel_generation()
			_apply_pending_seed()
@export var anchor_offset: Vector2

func _init() -> void:
	post_process.connect(func(renderer, tml, tiled_layer): _post_process(tml, tiled_layer))
	marker_post_process.connect(func(renderer, tml, marker, data): _marker_post_process(tml, marker, data))
	custom_post_process.connect(func(renderer, tml, layer): _custom_post_process(tml, layer))
	clear_tiles.connect(func(renderer, tml): _clear_tiles(tml))

func _enter_tree() -> void:
	_exiting_tree = false
	if level and not level.changed.is_connected(_on_level_changed):
		level.changed.connect(_on_level_changed)
		_on_level_changed()


func _ready() -> void:
	if generate_on_ready and not Engine.is_editor_hint():
		generate_and_render()


func _on_level_changed() -> void:
	# Defer during cold class registration. Generate Layout retries and reports a missing kernel.
	if Engine.is_editor_hint() and not generator and not EdgarGodot.Binding.factory().is_valid():
		return
	_rebuild_generator()

func _rebuild_generator() -> void:
	var replacement := EdgarGodotGenerator.from_resource(level)
	if replacement:
		replacement.inject_seed(seed)
	generator = replacement


# A cancellation listener can start the next layout while the setter is still running.
func _apply_pending_seed() -> void:
	if _pending_seed and generator:
		_pending_seed = false
		generator.inject_seed(seed)


## Override to supply a procedural graph before either kind of generation.
func _prepare_level() -> void:
	pass


func _prepare_generation() -> bool:
	if _exiting_tree or is_queued_for_deletion() or _plan or _publishing or is_generating():
		return false
	_prepare_level()
	if not level:
		push_error("[EdgarGodot] Cannot generate layout: level is null.")
		return false
	if not generator:
		_rebuild_generator()
	if not generator:
		return false
	_apply_pending_seed()
	_request_id += 1
	_request_invalid = false
	return true


func _is_current_request(id: int) -> bool:
	return id == _request_id and not _request_invalid and not _exiting_tree and not is_queued_for_deletion()


func is_generating() -> bool:
	return generator != null and generator.is_generating()


func cancel_generation() -> void:
	_request_invalid = true
	if generator:
		generator.cancel_generation()


## Returns the accepted layout or an empty dictionary if no result is current.
## A rejected or cancelled search leaves the last committed layout in place.
func generate_layout() -> Dictionary:
	if not _prepare_generation():
		return {}
	var request := _request_id
	var generated := generator.generate_layout()
	if generated.is_empty() and _is_current_request(request):
		push_error("[EdgarGodot] Layout generation failed.")
	return _publish_layout(request, generated)


## Same result as generate_layout(), with a cooperative budget per frame.
func generate_layout_async(max_iterations: int = 64, max_milliseconds: int = 2) -> Dictionary:
	if not _prepare_generation():
		return {}
	var request := _request_id
	var generated := await generator.generate_layout_async(null, max_iterations, max_milliseconds)
	return _publish_layout(request, generated)


func _publish_layout(request: int, generated: Dictionary) -> Dictionary:
	if generated.is_empty() or not _is_current_request(request):
		return {}
	layout = generated
	for room in layout.rooms:
		room["edgar_layer"] = level.get_meta("nodes")[room.room].edgar_layer
		room["is_pivot"] = bool(level.get_meta("nodes")[room.room].get("is_pivot", false))

	anchor_offset = Vector2.ZERO
	for room in layout.rooms:
		if not room.is_pivot:
			continue
		var proxy := _template_source()
		var anchor := _get_anchor(room.template, proxy)
		var boundary := RenderPlan.boundary_of(_get_lnk(room.template, proxy))
		if boundary.is_empty():
			anchor_offset = -(Vector2(room.position) + anchor)
		else:
			anchor_offset = -_placement(room, boundary, Vector2.ZERO).point(anchor)
		break
	_publishing = true
	layout_generated.emit(layout)
	_publishing = false
	return generated if _is_current_request(request) and is_same(layout, generated) else {}


## Generate and paint only the layout accepted by this request.
func generate_and_render() -> bool:
	return _render_generated(generate_layout())


## Generation yields between frames. Painting a finished layout runs on the main thread.
func generate_and_render_async(max_iterations: int = 64, max_milliseconds: int = 2) -> bool:
	return _render_generated(await generate_layout_async(max_iterations, max_milliseconds))


func _render_generated(generated: Dictionary) -> bool:
	if generated.is_empty() or not is_same(layout, generated) or _exiting_tree or is_queued_for_deletion():
		return false
	return render()


func cell_offset() -> Vector2i:
	return Vector2i(anchor_offset) if anchor_offset_mode == AnchorOffsetMode.OFFSET_CELL_COORD else Vector2i.ZERO


func _placement(room: Dictionary, boundary: PackedVector2Array, offset: Vector2) -> EdgarRoomTransform2D:
	return EdgarRoomTransform2D.new(
		EdgarRoomTransform2D.bounds(boundary),
		EdgarRoomTransform2D.bounds(room.outline, room.position),
		room.transformation, offset)


## Paint the current layout. A nested call during painting is rejected.
func render() -> bool:
	if _plan:
		return false
	_plan = RenderPlan.new(layout)
	var error := _render_layout()
	# An extension may have edited the array in place.
	_release_translations()
	_plan = null
	if error.is_empty():
		render_completed.emit()
	elif render_failed.has_connections():
		render_failed.emit(error)
	else:
		push_warning(error)
	return error.is_empty()


func _render_layout() -> String:
	var error := _plan.prepare(tile_map_layers, accepts_room, _load_room.bind(_template_source()),
			_placement.bind(Vector2(cell_offset())))
	if not error.is_empty():
		return error
	# A filter on the last layer may have removed an earlier one.
	for target in _plan.targets:
		if not _can_paint(target):
			return RenderPlan.INTERRUPTED
	for target in _plan.targets:
		if not _can_paint(target) or not _render_layer(target):
			return RenderPlan.INTERRUPTED
	return ""


func _can_paint(target: RenderPlan.Target) -> bool:
	return not _exiting_tree and not is_queued_for_deletion() and is_same(layout, _plan.source) \
			and target.available(tile_map_layers)


func _render_layer(target: RenderPlan.Target) -> bool:
	var layer := target.layer
	clear(layer)
	if not _can_paint(target):
		return false
	var tile_size := Vector2(layer.tile_set.tile_size) if layer.tile_set else Vector2.ONE
	var id := layer.get_instance_id()
	if anchor_offset_mode == AnchorOffsetMode.OFFSET_TILEMAP:
		_remember_origin(layer, layer.position)
		# The anchor lives in tile coordinates. Position is relative to the parent.
		layer.position = _translated_layers[id] + layer.transform.basis_xform(anchor_offset * tile_size)
	else:
		_restore_position(layer)
	for job in target.rooms:
		var template := job.template
		if not is_instance_valid(template):
			return false
		for child in template.get_children():
			if not is_instance_valid(child) or child.get_parent() != template or child.is_queued_for_deletion():
				continue
			if child is TileMapLayer and child.name == target.source_name:
				_copy_tiles(child, layer, job.placement, job.operation, target.included, target.excluded)
			elif child.name == &"markers":
				if not _emit_markers(child, target, job.placement, job.pixels):
					return false
			else:
				custom_post_process.emit(self, layer, child)
			if not _can_paint(target):
				return false
		room_rendered.emit(layer, job.data, job.placement)
		if not _can_paint(target):
			return false
	post_process.emit(self, layer, target.source_name)
	return _can_paint(target)


func _origin_paths() -> Dictionary[NodePath, Vector2]:
	var paths: Dictionary[NodePath, Vector2] = {}
	if _translated_layers.is_empty():
		return paths
	# Detached nodes in different scenes have no relative path.
	var root: Node = self
	while root.get_parent():
		root = root.get_parent()
	for id in _translated_layers:
		var layer := instance_from_id(id) as TileMapLayer
		if layer and layer in tile_map_layers and (layer == root or root.is_ancestor_of(layer)):
			paths[get_path_to(layer)] = _translated_layers[id]
	return paths


func _remember_origin(layer: TileMapLayer, origin: Vector2) -> void:
	var id := layer.get_instance_id()
	if not _translated_layers.has(id):
		_translated_layers[id] = origin
		layer.tree_exiting.connect(_restore_position.bind(layer), CONNECT_ONE_SHOT)


func _restore_position(layer: TileMapLayer) -> void:
	var id := layer.get_instance_id()
	if _translated_layers.has(id):
		var position_before := _translated_layers[id]
		_translated_layers.erase(id)
		var restore := _restore_position.bind(layer)
		if layer.tree_exiting.is_connected(restore):
			layer.tree_exiting.disconnect(restore)
		layer.position = position_before


func _release_translations(all := false) -> void:
	if _translated_layers.is_empty():
		return
	for id in _translated_layers.keys():
		var layer := instance_from_id(id) as TileMapLayer
		if not is_instance_valid(layer):
			_translated_layers.erase(id)
		elif all or layer not in tile_map_layers:
			_restore_position(layer)


## Override for dynamic culling. Metadata inclusion lists take precedence.
func accepts_room(layer: TileMapLayer, room: Dictionary) -> bool:
	return _allowed(room.room, layer.get_meta("room_inclusions", {}), layer.get_meta("room_exceptions", {})) \
		and _allowed(int(room.get("edgar_layer", 0)), layer.get_meta("edgar_layer_inclusions", {}), layer.get_meta("edgar_layer_exceptions", {}))


func _allowed(key: Variant, included: Dictionary, excluded: Dictionary) -> bool:
	return bool(included.get(key, false)) if not included.is_empty() else not excluded.get(key, false)


func _copy_tiles(source: TileMapLayer, layer: TileMapLayer, placement: EdgarRoomTransform2D,
		operation: int, included: Dictionary, excluded: Dictionary) -> void:
	# One source layer, one transformation. Per-cell TileData overrides keep
	# their own entry, and edits between rooms are visible on the next copy.
	var swaps: Dictionary[TileData, Vector4i] = {}
	var filtered := not included.is_empty() or not excluded.is_empty()
	for cell in source.get_used_cells():
		var atlas := source.get_cell_atlas_coords(cell)
		var tile := Vector4i(source.get_cell_source_id(cell), atlas.x, atlas.y, source.get_cell_alternative_tile(cell))
		if filtered and not _allowed(tile, included, excluded):
			continue
		var data := source.get_cell_tile_data(cell)
		if data:
			if not swaps.has(data):
				swaps[data] = _get_swap_data(data, operation)
			var swap := swaps[data]
			if swap.x >= 0:
				tile = swap
		layer.set_cell(placement.cell(cell), tile.x, Vector2i(tile.y, tile.z), tile.w)


func _emit_markers(group: Node, target: RenderPlan.Target, placement: EdgarRoomTransform2D, pixels: Vector2) -> bool:
	var group_transform := Transform2D.IDENTITY
	if group is Node2D:
		group_transform = group.transform
	var to_cells := placement.transform * Transform2D.IDENTITY.scaled(Vector2.ONE / pixels.max(Vector2.ONE))
	for marker in group.get_children():
		if not is_instance_valid(marker) or marker.is_queued_for_deletion() or marker.get_parent() != group:
			continue
		var data: Variant = null
		if marker is Node2D:
			var mapping: Transform2D = to_cells * group_transform * marker.transform
			if marker is Marker2D:
				data = mapping.origin
			elif marker is Line2D:
				data = mapping * marker.points
			elif marker is Polygon2D:
				data = mapping * (Transform2D(0.0, marker.offset) * marker.polygon)
		marker_post_process.emit(self, target.layer, marker, data)
		if not _can_paint(target):
			return false
		if not is_instance_valid(group) or group.is_queued_for_deletion():
			break
	return true


## Do not call [code]super()[/code] here. [br]
## [code]super()[/code] will execute [code]tile_map_layer._post_process(self)[/code]. [br]
func _post_process(tile_map_layer: TileMapLayer, tiled_layer: String) -> void:
	if tile_map_layer.has_method("_post_process"):
		tile_map_layer._post_process(self, tiled_layer)

## data stores coordinates relative to the tile_map_layer instead of world position.
func _marker_post_process(tile_map_layer: TileMapLayer, marker: Node, data: Variant) -> void:
	pass

func _custom_post_process(tile_map_layer: TileMapLayer, layer: Node) -> void:
	pass

func _clear_tiles(tile_map_layer: TileMapLayer) -> void:
	tile_map_layer.clear()

func clear(tile_map_layer: TileMapLayer) -> void:
	clear_tiles.emit(self, tile_map_layer)

func _exit_tree() -> void:
	_exiting_tree = true
	cancel_generation()
	_release_translations(true)
	# Clean up signal connections
	if level and level.changed.is_connected(_on_level_changed):
		level.changed.disconnect(_on_level_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Generating with detached layers does not require a SceneTree.
		_release_translations(true)


func _get_swap_data(tile_data: TileData, transformation: int) -> Vector4i:
	var data := _get_tile_data_property(tile_data, "tileswap%d" % int(transformation))
	if data is Color:
		return Vector4(data.r8, data.g8, data.b8, data.a8)
	elif data is Vector4 or data is Vector4i:
		return data

	return Vector4i(-1, 0, 0, 0)

func _get_tile_data_property(tile_data: TileData, key: String) -> Variant:
	if not tile_data:
		return null
	if tile_data.has_custom_data(key):
		var custom_data := tile_data.get_custom_data(key)
		return custom_data
	if tile_data.has_meta(key):
		return tile_data.get_meta(key)

	return null


static func _template_source() -> GDScript:
	var proxy := EdgarGodot.get_proxy()
	return proxy if proxy else SceneTemplate


func _load_room(template: String, proxy: GDScript = null) -> Node:
	var source := proxy if proxy else _template_source()
	if _plan and source.has_method(&"load_room_cached"):
		return source.call(&"load_room_cached", template, _plan.template_cache) as Node
	return source.call(&"load_room", template) as Node


func _get_anchor(template: String, proxy: GDScript = null) -> Vector2:
	var source := proxy if proxy else _template_source()
	var anchor: Variant = source.call(&"get_anchor", template)
	return Vector2(anchor) if anchor is Vector2 or anchor is Vector2i else Vector2.ZERO


func _get_lnk(template: String, proxy: GDScript = null) -> Dictionary:
	var source := proxy if proxy else _template_source()
	var link: Variant = source.call(&"get_lnk", template)
	return link if link is Dictionary else {}
