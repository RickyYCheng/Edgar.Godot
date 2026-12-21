# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Ink := preload("../shared/ink.gd")
const Vault := preload("vault.gd")
const CHARCOAL := preload("../fog_of_war/charcoal.gdshader")
const STEP := 0.105
const FEET := Vector2(0, 38)

@export_enum("Vault:0", "Sight:1", "Streaming:2", "Graph:4", "Co-op:6") var page := 0

@onready var edgar_renderer: EdgarRenderer2D = $EdgarRenderer2D
@onready var world: Node2D = $World
@onready var margins := $World/Margins
@onready var rooms := $World/Rooms
@onready var trail := $World/Trail
@onready var player := $World/Wick
@onready var companion := $World/Rook
@onready var fog: EdgarFogOfWar2D = $World/Fog
@onready var chart := $Minimap
@onready var hud := $Guide
@onready var chimes := $Chimes

var vault: Vault
var cell := Vector2i.ZERO
var remote_cell := Vector2i.ZERO
var fog_origin := Vector2i.ZERO
var generation := 0
var close := false
var loaded := 0
var include_companion := true
var _cooldown := 0.0
var _has_fog := false
var _streams := false
var _zoom := 1.0
var _focus := Vector2.ZERO


func _ready() -> void:
	hud.page = page
	_has_fog = page in [1, 6]
	_streams = page in [2, 6]
	close = _has_fog or _streams
	chart.fogged = _has_fog
	chart.cell_pressed.connect(func(p: Vector2): walk_to(Vector2i(p.floor())))
	companion.guest = true
	if _has_fog:
		fog.material = ShaderMaterial.new()
		fog.material.shader = CHARCOAL
	if _streams:
		edgar_renderer.tile_map_layers.clear()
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
	margins.streamed = _streams
	margins.loaded = chart.active
	rooms.build(vault, edgar_renderer, _streams)
	cell = vault.entry
	remote_cell = cell + Vector2i.RIGHT
	player.position = Vault.pixel(cell) + FEET
	companion.position = Vault.pixel(remote_cell) + FEET
	player.face = 1
	_cooldown = 0
	_clear_route()
	chart.discovered.clear()
	chart.active.clear()
	fog.visible = _has_fog
	if _has_fog:
		var bounds := vault.floor_map.bounds.grow(3)
		fog_origin = bounds.position
		fog.position = Vector2(fog_origin * Vault.TILE)
		fog.field = EdgarFogGrid.new(bounds.size)
		_sight()
	hud.map_seed = value
	hud.total = vault.keys.size()
	hud.count = 0
	hud.won = false
	hud.status = ""
	_refresh_rooms()
	_framing(true)
	_guide()


func _sight() -> void:
	if not _has_fog:
		return
	var observers: Array[Vector2i] = [cell]
	if companion.visible:
		observers.append(remote_cell)
	vault.update_sight(fog.field, observers, fog_origin, 8)
	_update_discovery()


func _update_discovery() -> void:
	# Positions can be newer than a manual fog update. Use the local mask on both peers.
	chart.discovered.clear()
	for at in vault.floor_map.cells:
		if fog.field.state_at(at - fog_origin) != EdgarFogGrid.State.HIDDEN:
			chart.discovered[vault.floor_map.room_at(at)] = true
	chart.queue_redraw()


func _refresh_rooms() -> void:
	if not _streams:
		return
	var observers := PackedVector2Array([world.to_global(Vault.pixel(cell))])
	if include_companion and companion.visible:
		observers.append(world.to_global(Vault.pixel(remote_cell)))
	loaded = rooms.refresh(observers)
	chart.active.clear()
	for id in rooms.chunks:
		if rooms.chunks[id].is_loaded():
			chart.active[id] = true
	margins.queue_redraw()
	chart.queue_redraw()


func _framing(snap := false) -> void:
	var bounds := Rect2(vault.floor_map.bounds)
	var ratio := Vector2(1184, 509) / (bounds.size + Vector2(1.4, 1.4))
	_zoom = (0.74 if close else minf(ratio.x, ratio.y) / Vault.TILE)
	chart.visible = close
	margins.overview = not close and not _has_fog and page == 0
	margins.queue_redraw()
	if snap:
		world.scale = Vector2.ONE * _zoom
		_camera(1.0)


func _camera(weight: float) -> void:
	var bounds := Rect2(vault.floor_map.bounds)
	bounds = Rect2(bounds.position * Vault.TILE, bounds.size * Vault.TILE)
	world.scale = world.scale.lerp(Vector2.ONE * _zoom, weight)
	var wanted := bounds.get_center()
	if close:
		var span := (bounds.size * 0.5 - Vector2(500, 234) / _zoom).max(Vector2.ZERO)
		wanted = (player.position - FEET).clamp(wanted - span, wanted + span)
	_focus = _focus.lerp(wanted, weight)
	world.position = (Vector2(640, 365) - _focus * world.scale).round()


func _guide() -> void:
	hud.hints.assign(["WASD MOVE", "CLICK WALK", "M " + ("OVERVIEW" if close else "ZOOM IN"), "G NEW SEED"])
	hud.detail = ""
	if _streams:
		hud.detail = "%d / %d LOADED" % [loaded, rooms.chunks.size()]
	elif _has_fog:
		hud.detail = "SIGHT  8"
	if _has_fog:
		hud.hints.insert(2, "F BRUSH")
	hud.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu or not vault:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_G: _generate((edgar_renderer.seed + 1) % 10000)
			KEY_R: _generate(edgar_renderer.seed)
			KEY_F:
				if _has_fog:
					fog.material.shader = null if fog.material.shader else CHARCOAL
			KEY_M:
				close = not close
				_framing()
				_guide()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var point: Vector2 = world.get_global_transform_with_canvas().affine_inverse() * event.position
		walk_to(Vector2i((point / Vault.TILE).floor()))


func _clear_route() -> void:
	trail.route.clear()
	trail.queue_redraw()


func walk_to(destination: Vector2i) -> void:
	_clear_route()
	if vault.escaped:
		return
	if _has_fog and fog.field.state_at(destination - fog_origin) == EdgarFogGrid.State.HIDDEN:
		return
	trail.route = vault.route(cell, destination)
	if not trail.route.is_empty():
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
	_cooldown = maxf(0, _cooldown - delta)
	if _cooldown > 0:
		return
	var dir := _direction()
	if dir != Vector2i.ZERO:
		_clear_route()
	elif not trail.route.is_empty():
		dir = trail.route.pop_front() - cell
		trail.queue_redraw()
	if dir != Vector2i.ZERO:
		_step(dir)
		_cooldown = STEP


func _step(dir: Vector2i) -> void:
	var next := vault.step(cell, dir)
	if next == cell:
		_clear_route()
		return
	cell = next
	_sight()
	_refresh_rooms()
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
		chimes.pickup(count, vault.keys.size())
		player.squash = 0.15
	if vault.escaped and not hud.won:
		_clear_route()
		margins.queue_redraw()
	hud.won = vault.escaped
	_guide()


func _process(delta: float) -> void:
	if not vault:
		return
	_animate(player, cell, delta)
	if companion.visible:
		_animate(companion, remote_cell, delta)
		chart.companion = Vector2(remote_cell) + Vector2(0.5, 0.5)
	_camera(1.0 - exp(-delta * 10.0))


func _animate(actor: Node2D, at: Vector2i, delta: float) -> void:
	var target := Vault.pixel(at) + FEET
	if actor.position == target:
		actor.stride = 0.0
		return
	if actor.position.x != target.x:
		actor.face = signf(target.x - actor.position.x)
	actor.stride += delta * PI / STEP
	actor.position = actor.position.move_toward(target, delta * Vault.TILE / STEP)
