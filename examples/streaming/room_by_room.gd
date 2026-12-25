# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/network/coop.gd"
## Only this example shows the room lifecycle. The minimap remains a floor plan.

const Tuner := preload("tuner.gd")
const COUNTDOWN_INTERVAL_MS := 100

@export var streaming: StreamPolicy
## Aim the local player's view with the mouse. Edit the shapes under World/Sight.
@export var sight_enabled := false:
	set(value):
		sight_enabled = value
		if is_node_ready():
			_update_sight_area()
			_guide()

@onready var tuner: Tuner = $Tuner
@onready var _ranges: Node2D = $World/Ranges
@onready var _sight_area: Area2D = $World/Sight

var _next_countdown := 0


func _ready() -> void:
	if not streaming:
		streaming = StreamPolicy.new()
	rooms.policy = streaming
	rooms.sight_mask = _sight_area.collision_layer
	_sight_area.draw.connect(_draw_sight)
	_update_sight_area()
	margins.show_unloaded = true
	margins.loaded = rooms.active
	rooms.active_changed.connect(margins.queue_redraw)
	tuner.bind_policy(streaming)
	tuner.toggled.connect(_framing)
	tuner.step_requested.connect(_advance_clock)
	_ranges.draw.connect(_draw_ranges)
	super()
	tuner.preview_changed.connect(_preview)
	rooms.active_changed.connect(_show_count)


func _show_count() -> void:
	if not is_instance_valid(hud):
		return
	var detail := "%d / %d LOADED" % [loaded, rooms.chunks.size()]
	if tuner.expanded and streaming.unload_delay > 0:
		var next := INF
		for id in rooms.active:
			var chunk: EdgarLoadableRenderer2D = rooms.chunks[id]
			if chunk.unload_pending:
				next = minf(next, chunk.unload_remaining)
		if next < INF:
			detail += "    NEXT %.2fS" % next
	if detail != hud.detail:
		hud.detail = detail
		hud.queue_redraw()


func _guide() -> void:
	super()
	hud.hints.insert(2, "T CLOSE" if tuner.expanded else "T TUNE")
	hud.hints.insert(3, "V HIDE SIGHT" if sight_enabled else "V SIGHT")
	if tuner.expanded:
		hud.status = tuner.hint(hud.status if party.peer else "")
	elif sight_enabled and not party.peer:
		hud.status = "AIM WITH THE MOUSE    ROOMS IN THE BEAM STAY LOADED"
	_show_count()


func _view_rect() -> Rect2:
	if tuner.expanded:
		return Rect2(38, 111, 912, 508)
	return super()


func _unhandled_input(event: InputEvent) -> void:
	if vault and not hud.menu and event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_T:
				tuner.toggle()
				return
			KEY_V:
				sight_enabled = not sight_enabled
				return
	super(event)


func _advance_clock() -> void:
	for chunk: EdgarLoadableRenderer2D in rooms.chunks.values():
		chunk.advance_unload(1.0)
	_show_count()


func _process(delta: float) -> void:
	super(delta)
	tuner.visible = not hud.menu and vault != null
	if sight_enabled and tuner.visible and not get_viewport().gui_get_hovered_control():
		var aim := world.get_local_mouse_position() - _sight_area.position
		if not aim.is_zero_approx():
			_sight_area.rotation = aim.angle()
	if tuner.visible and tuner.expanded and streaming.unload_delay > 0:
		var now := Time.get_ticks_msec()
		if now >= _next_countdown:
			_next_countdown = now + COUNTDOWN_INTERVAL_MS
			_show_count()


func _preview() -> void:
	_guide()
	_ranges.visible = tuner.preview() != &""
	_ranges.queue_redraw()


func _refresh_rooms() -> void:
	_sight_area.position = Vault.pixel(cell)
	super()
	if _ranges.visible:
		_ranges.queue_redraw()


func _update_sight_area() -> void:
	_sight_area.monitorable = sight_enabled
	_sight_area.visible = sight_enabled


func _draw_sight() -> void:
	for owner_id in _sight_area.get_shape_owners():
		if _sight_area.is_shape_owner_disabled(owner_id):
			continue
		_sight_area.draw_set_transform_matrix(_sight_area.shape_owner_get_transform(owner_id))
		for i in _sight_area.shape_owner_get_shape_count(owner_id):
			var shape := _sight_area.shape_owner_get_shape(owner_id, i)
			shape.draw(_sight_area.get_canvas_item(), Color(Ink.GOLD, 0.25))


func _draw_ranges() -> void:
	if tuner.preview() == &"room_hops":
		_draw_links()
		return
	_draw_observer(Vault.pixel(cell))
	if include_companion and companion.visible:
		_draw_observer(Vault.pixel(remote_cell))


func _draw_observer(center: Vector2) -> void:
	var radius := streaming.preload_margin
	if tuner.preview() == &"unload_margin":
		_box(center, radius + streaming.unload_margin, Ink.GOLD)
	_box(center, radius, Ink.MINT)


func _draw_links() -> void:
	var pen := 1.0 / _zoom
	for id in rooms.linked:
		var depth: int = rooms.linked[id]
		var tint := Ink.MINT if depth == 0 else Ink.GOLD
		var outline := vault.outline(id)
		outline.append(outline[0])
		_ranges.draw_polyline(outline, Ink.INK, 6 * pen, true)
		_ranges.draw_polyline(outline, tint, 2.5 * pen, true)
		if depth > 0 and not vault.floor_map.rooms[id].is_corridor:
			var at := Vault.pixel(vault.centers[id]) - Vector2(0, 3 * Vault.TILE)
			Ink.dot(_ranges, at, 15 * pen, Ink.INK)
			Ink.write(_ranges, str(depth), at - Vector2(0, 7 * pen), 14 * pen, tint, 0.5)


func _box(center: Vector2, tiles: float, tint: Color) -> void:
	var pen := 1.0 / _zoom
	if tiles == 0.0:
		_ranges.draw_circle(center, Vault.TILE * 0.52, tint, false, 3.0 * pen, true)
		return
	var half := Vector2.ONE * tiles * Vault.TILE
	var rect := Rect2(center - half, half * 2.0)
	_ranges.draw_rect(rect, Color(tint, 0.055))
	_ranges.draw_rect(rect, Ink.INK, false, 5.0 * pen, true)
	_ranges.draw_rect(rect, tint, false, 2.0 * pen, true)
	for corner in [rect.position, rect.end, center + Vector2(half.x, -half.y), center + Vector2(-half.x, half.y)]:
		Ink.dot(_ranges, corner, 4.0 * pen, tint)
