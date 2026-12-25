# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Ink := preload("../ink.gd")
const Vault := preload("vault.gd")
const Walker := preload("walker.gd")
const STEP := Walker.STEP
const FEET := Vector2(0, 38)

@onready var edgar_renderer: EdgarRenderer2D = $EdgarRenderer2D
@onready var world: Node2D = $World
@onready var margins := $World/Margins
@onready var rooms := $World/Rooms
@onready var trail := $World/Trail
@onready var player := $World/Wick
@onready var chart := $Minimap
@onready var hud := $Guide
@onready var chimes := $Chimes

var vault: Vault
var cell := Vector2i.ZERO
var generation := 0
var close := true
var _cooldown := 0.0
var _zoom := 1.0
var _focus := Vector2.ZERO
var _previous_target := Vector2.ZERO
var _anchor := Vector2.ZERO
var _frame := Rect2()


func _ready() -> void:
	chart.cell_pressed.connect(_map_pressed)
	_generate(edgar_renderer.seed)


func _generate(value: int) -> void:
	edgar_renderer.seed = value
	if not edgar_renderer.generate_and_render():
		hud.status = "COULD NOT PLACE ROOMS. PRESS G TO RETRY."
		hud.queue_redraw()
		return
	generation += 1
	vault = Vault.new(edgar_renderer.layout, edgar_renderer.cell_offset())
	margins.vault = vault
	rooms.build(vault, edgar_renderer)
	cell = vault.entry
	_cooldown = 0
	_clear_route()
	hud.map_seed = value
	hud.total = vault.keys.size()
	hud.count = 0
	hud.won = false
	hud.status = ""
	_place()
	_guide()


func _place() -> void:
	player.place(Vault.pixel(cell) + FEET)
	_framing(true)


func _framing(snap := false) -> void:
	var bounds := Rect2(vault.floor_map.bounds)
	chart.visible = close or chart.show_in_overview
	_frame = _view_rect()
	var ratio := _frame.size / (bounds.size + Vector2(1.4, 1.4))
	# Keep the number of columns constant when the inspector opens beside the world.
	_zoom = _frame.size.x / (25.0 * Vault.TILE) if close else minf(ratio.x, ratio.y) / Vault.TILE
	margins.queue_redraw()
	if snap:
		_camera(0.0, true)


func _view_rect() -> Rect2:
	if not close and chart.visible:
		return Rect2(38, 111, 912, 508)
	return Rect2(48, 111, 1184, 508)


func _camera(delta: float, snap := false) -> void:
	var elapsed := delta * 11.0
	var weight := 1.0 if snap else 1.0 - exp(-elapsed)
	var bounds := Rect2(vault.floor_map.bounds)
	bounds = Rect2(bounds.position * Vault.TILE, bounds.size * Vault.TILE)
	world.scale = world.scale.lerp(Vector2.ONE * _zoom, weight)
	var wanted := bounds.get_center()
	if close:
		# Leave room for the chart even at the upper-right edge.
		var width := _frame.size.x / 1184.0
		var first := (bounds.position + Vector2(500 * width, 214) / _zoom).min(wanted)
		var last := (bounds.end - Vector2(230 * width, 222) / _zoom).max(wanted)
		wanted = (player.position - FEET).clamp(first, last)
	_focus = wanted if snap else Walker.follow(_focus, _previous_target, wanted, elapsed)
	_previous_target = wanted
	_anchor = _anchor.lerp(_frame.get_center(), weight)
	world.position = _anchor - _focus * world.scale
	chart.position.y = lerpf(chart.position.y, 90.0 if close else 271.0, weight)


func _statistics() -> String:
	return ""


func _guide() -> void:
	hud.hints.assign(["WASD MOVE", "CLICK WALK", "M " + ("OVERVIEW" if close else "ZOOM IN"), "G NEW SEED"])
	hud.detail = _statistics()
	hud.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu or not vault:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_G: _generate((edgar_renderer.seed + 1) % 10000)
			KEY_R: _generate(edgar_renderer.seed)
			KEY_M:
				close = not close
				_framing()
				_guide()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = world.get_global_transform_with_canvas().affine_inverse() * event.position
		walk_to(Vector2i((point / Vault.TILE).floor()))


func _clear_route() -> void:
	if trail.route.is_empty():
		return
	trail.route.clear()
	trail.queue_redraw()


func _map_pressed(point: Vector2) -> void:
	walk_to(Vector2i(point.floor()))


func walk_to(destination: Vector2i) -> void:
	_clear_route()
	if vault.escaped:
		return
	trail.route = vault.route(cell, destination)
	if not trail.route.is_empty():
		trail.queue_redraw()
		chimes.ping()


func _direction() -> Vector2i:
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		return Vector2i.LEFT
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		return Vector2i.RIGHT
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		return Vector2i.UP
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		return Vector2i.DOWN
	return Vector2i.ZERO


func _physics_process(delta: float) -> void:
	if not vault or hud.menu or vault.escaped:
		return
	_cooldown = _cooldown - delta if _cooldown > 0 else 0.0
	if _cooldown > 0.000001:
		return
	var dir := _direction()
	if dir != Vector2i.ZERO:
		_clear_route()
	elif not trail.route.is_empty():
		dir = trail.route.pop_front() - cell
		trail.queue_redraw()
	if dir != Vector2i.ZERO:
		_step(dir)
		# Carry the partial tick so walking speed is independent of tick rate.
		_cooldown += STEP


func _step(dir: Vector2i) -> void:
	var next := vault.step(cell, dir)
	if next == cell:
		_clear_route()
		return
	cell = next
	_rewards()


func _rewards() -> void:
	var count := 0
	for i in vault.keys.size():
		if vault.collected & (1 << i):
			count += 1
	if hud.count != count:
		rooms.update_keys()
		margins.queue_redraw()
		hud.count = count
		hud.queue_redraw()
		chimes.pickup(count, vault.keys.size())
		player.squash = 0.15
	if vault.escaped and not hud.won:
		_clear_route()
		margins.queue_redraw()
	hud.won = vault.escaped


func _process(delta: float) -> void:
	if not vault:
		return
	player.walk(Vault.pixel(cell) + FEET, delta)
	_camera(delta)
