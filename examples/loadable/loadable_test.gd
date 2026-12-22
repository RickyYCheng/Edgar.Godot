# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../network/network_test.gd"
## Only this example shows the room lifecycle. The minimap remains a floor plan.

const Tuner := preload("tuner.gd")
const COUNTDOWN_INTERVAL_MS := 100

@onready var tuner: Tuner = $Tuner
@onready var _ranges: Node2D = $World/Ranges

var _next_countdown := 0


func _ready() -> void:
	if not streaming:
		streaming = StreamPolicy.new()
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
	if tuner.expanded:
		hud.status = tuner.hint(hud.status if party.peer else "")
	_show_count()


func _view_rect() -> Rect2:
	if tuner.expanded:
		return Rect2(38, 111, 912, 508)
	return super()


func _unhandled_input(event: InputEvent) -> void:
	if vault and not hud.menu and event is InputEventKey and event.pressed \
			and not event.echo and event.keycode == KEY_T:
		tuner.toggle()
		return
	super(event)


func _advance_clock() -> void:
	for chunk: EdgarLoadableRenderer2D in rooms.chunks.values():
		chunk.advance_unload(1.0)
	_show_count()


func _process(delta: float) -> void:
	super(delta)
	tuner.visible = not hud.menu and vault != null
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
	super()
	if _ranges.visible:
		_ranges.queue_redraw()


func _draw_ranges() -> void:
	_draw_observer(Vault.pixel(cell))
	if include_companion and companion.visible:
		_draw_observer(Vault.pixel(remote_cell))


func _draw_observer(center: Vector2) -> void:
	var radius := streaming.region_radius
	if tuner.preview() == &"region_radius":
		_box(center, radius, Ink.BONE)
		return
	radius += streaming.preload_margin
	if tuner.preview() == &"unload_margin":
		_box(center, radius + streaming.unload_margin, Ink.GOLD)
	_box(center, radius, Ink.MINT)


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
