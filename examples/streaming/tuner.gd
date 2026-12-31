# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Control
## Local controls for the demonstration. Edit the scene's stream config during play.

signal toggled
signal step_requested
signal preview_changed

const Ink := preload("../shared/ink.gd")
const StreamConfig2D := preload("../shared/dungeon/stream_config_2d.gd")
const Clock := EdgarLoadableRenderer2D.UnloadClock
const SHEET := preload("tuner.svg")
const PANEL := Rect2(967, 279, 292, 344)
const VALUE_X := 206.0
const BUTTON_OFFSET := 51.0
const FIRST_ROW := 73.0
const ROW_HEIGHT := 36.0
const FIELDS := [&"preload_margin", &"unload_margin", &"room_hops", &"unload_delay"]
const LABELS := ["PRELOAD", "BUFFER", "ROOM HOPS", "DELAY"]
const STEPS := [0.5, 0.5, 1, 0.25]
const CLOCKS := ["GAME", "REAL TIME", "MANUAL"]
const RUST := Color("a33e28")
const GREEN := Color("206351")

var expanded := false
var _mounted := false
var _config: StreamConfig2D
var _initial_config: StreamConfig2D
var _hover := -1
var _tab_rect: Rect2


func _enter_tree() -> void:
	_mounted = true
	if _config:
		_config.changed.connect(_refresh)


func _exit_tree() -> void:
	_mounted = false
	if _config:
		_config.changed.disconnect(_refresh)


func _ready() -> void:
	_tab_rect = get_rect()
	mouse_exited.connect(_highlight.bind(-1))


func bind_config(config: StreamConfig2D) -> void:
	if _config == config:
		return
	if _config and _mounted:
		_config.changed.disconnect(_refresh)
	_config = config
	_initial_config = config.duplicate()
	if _mounted:
		_config.changed.connect(_refresh)
		_refresh()


func toggle() -> void:
	expanded = not expanded
	var rect := PANEL if expanded else _tab_rect
	position = rect.position
	size = rect.size
	_hover = -1
	toggled.emit()
	_refresh()


func _highlight(row: int) -> void:
	if _hover != row:
		_hover = row
		if expanded:
			_refresh()
		else:
			queue_redraw()


func _refresh() -> void:
	queue_redraw()
	preview_changed.emit()


func hint(fallback := "") -> String:
	match _hover:
		1: return "MINT LINE    LOAD ROOMS WITHIN THIS MANY TILES"
		2: return "GOLD LINE    KEEP LOADED ROOMS FOR THIS MANY EXTRA TILES"
		3: return "ONE HOP LOADS THE HALL AND THE ROOM BEYOND IT    TRY M"
		4: return "WAIT THIS MANY SECONDS AFTER THE LAST CHECK MISSES"
		5: return "KEEP ALL ROOMS INSIDE THE CAMERA    TRY M FOR OVERVIEW"
		6: return "CLICK TO CYCLE GAME TIME / REAL TIME / MANUAL STEPS"
		7: return "RESTORE THE SETTINGS FROM THE SCENE INSPECTOR"
		8:
			if _config.unload_clock == Clock.MANUAL:
				if _config.unload_delay <= 0:
					return "RAISE DELAY TO START AN UNLOAD TIMER"
				return "ADVANCE UNLOAD TIMERS BY ONE SECOND"
			return "KEEP THE CAMERA COVERED AND DELAY UNLOADING"
	if not fallback.is_empty():
		return fallback
	return "USE + AND - OR SCROLL    HOLD SHIFT FOR LARGER STEPS"


func preview() -> StringName:
	return FIELDS[_hover - 1] if expanded and _hover >= 1 and _hover <= 3 else &""


func _row(point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return -1
	var top := FIRST_ROW - ROW_HEIGHT * 0.5
	if not expanded or point.y < top:
		return 0
	if point.y >= top + 6 * ROW_HEIGHT:
		return 7 if point.x < size.x * 0.5 else 8
	return 1 + floori((point.y - top) / ROW_HEIGHT)


func _gui_input(event: InputEvent) -> void:
	if not _config or not event is InputEventMouse:
		return
	var row := _row(event.position)
	_highlight(row)
	if not event is InputEventMouseButton or not event.pressed or row < 0:
		return
	var wheel: bool = event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	if event.button_index != MOUSE_BUTTON_LEFT and not (wheel and row >= 1 and row <= 4):
		return
	accept_event()
	match row:
		0: toggle()
		1, 2, 3, 4:
			var increase: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
			if not wheel:
				increase = event.position.x > VALUE_X
				var button_x := VALUE_X + (BUTTON_OFFSET if increase else -BUTTON_OFFSET)
				if absf(event.position.x - button_x) > 19.0:
					return
			var unit: Variant = 5 if event.shift_pressed else STEPS[row - 1]
			var key: StringName = FIELDS[row - 1]
			_config.set(key, _config.get(key) + (unit if increase else -unit))
		5: _config.include_viewport = not _config.include_viewport
		6: _config.unload_clock = (int(_config.unload_clock) + 1) % CLOCKS.size() as EdgarLoadableRenderer2D.UnloadClock
		7: _config.copy_from(_initial_config)
		8:
			if _config.unload_clock == Clock.MANUAL:
				step_requested.emit()
			else:
				_config.copy_from(StreamConfig2D.camera())


func _draw() -> void:
	if not _config:
		return
	if not expanded:
		_tab()
		return
	draw_texture_rect(SHEET, Rect2(Vector2.ZERO, size), false)
	Ink.write(self, "ROOM RULES", Vector2(31, 23), 14, Ink.GOLD, 0, 0.22)
	Ink.write(self, "X", Vector2(254, 23), 14, Ink.GOLD if _hover == 0 else Ink.BONE, 0.5, 0.22)
	for i in FIELDS.size():
		var y := FIRST_ROW + ROW_HEIGHT * i
		var value: float = _config.get(FIELDS[i])
		_label(LABELS[i], i + 1)
		for side in [-1, 1]:
			var at := Vector2(VALUE_X + side * BUTTON_OFFSET, y)
			Ink.dot(self, at, 12.5, RUST if _hover == i + 1 else Ink.INK)
			draw_line(at - Vector2(5, 0), at + Vector2(5, -0.4), Ink.BONE, 2.6, true)
			if side > 0:
				draw_line(at - Vector2(0, 5), at + Vector2(0.2, 5), Ink.BONE, 2.6, true)
		var text := str(int(value)) if value == floorf(value) else String.num(value, 2)
		if i == 2 and value == 0:
			text = "OFF"
		elif i == 3:
			text += "S"
		Ink.write(self, text, Vector2(VALUE_X, y - 6), 12, RUST, 0.5, 0.22)
	_label("KEEP VIEW", 5)
	var enabled := _config.include_viewport
	Ink.write(self, "ON" if enabled else "OFF", Vector2(206, 211), 12, GREEN if enabled else RUST, 0.5, 0.22)
	_label("CLOCK", 6)
	Ink.write(self, CLOCKS[_config.unload_clock], Vector2(206, 247), 12, GREEN, 0.5, 0.22)
	_button("RESET", 7, 78)
	_button("+1 SEC" if _config.unload_clock == Clock.MANUAL else "SMOOTH", 8, 206)


func _label(text: String, row: int) -> void:
	var tint := RUST if _hover == row else Ink.INK
	Ink.write(self, text, Vector2(27, FIRST_ROW - 6 + (row - 1) * ROW_HEIGHT), 11.2, tint, 0, 0.22)


func _button(text: String, row: int, x: float) -> void:
	draw_line(Vector2(x - 54, 298), Vector2(x + 53, 296), RUST if row == _hover else Ink.INK, 31, true)
	Ink.write(self, text, Vector2(x, 291), 12, Ink.GOLD if _hover == row else Ink.BONE, 0.5, 0.21)


func _tab() -> void:
	var color := Ink.GOLD if _hover == 0 else Ink.BONE
	var paper := PackedVector2Array([Vector2(8, 10), Vector2(152, 6), Vector2(163, 28),
		Vector2(151, 46), Vector2(8, 49), Vector2(4, 36), Vector2(8, 10)])
	draw_colored_polygon(paper, Ink.INK)
	draw_polyline(paper, color, 2.0, true)
	for i in 3:
		var y := 20 + i * 8
		draw_line(Vector2(20, y), Vector2(45, y - 1), color, 1.7, true)
		Ink.dot(self, Vector2([27, 39, 31][i], y), 3.4, Ink.GOLD)
	Ink.write(self, "T TUNE", Vector2(65, 21), 14, color, 0, 0.21)
