# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Relic := preload("../shared/relic.gd")
const Survey := preload("../minimap/survey.gd")
const TILE := 64

@export_enum("Tiled:3", "Scene:5") var page := 3

@onready var edgar_renderer := $EdgarRenderer2D
@onready var player := $Climber
@onready var terrain: TileMapLayer = $Terrain
@onready var camera: Camera2D = $Camera
@onready var sky := $Sky/Backdrop
@onready var dressing := $Dressing
@onready var hud := $HUD/Guide

var keys: Array[Relic] = []
var gate: Relic
var spawn := Vector2.ZERO
var bounds := Rect2()
var overview := false
var survey: Survey
var _chart_open := true
var _pressed := false
var _floor_y := 0.0
var _look := 1.0


func _ready() -> void:
	hud.page = page
	hud.hints.assign(["AD RUN", "SPACE JUMP", "WS CLIMB", "M MAP", "G SEED"])
	sky.mine = page == 5
	if sky.mine:
		survey = Survey.new()
		survey.position = Vector2(583, 3)
		$HUD.add_child(survey)
		hud.hints.insert(4, "V CHART")
	_generate(edgar_renderer.seed)


func _generate(value: int) -> void:
	edgar_renderer.seed = value
	if not edgar_renderer.generate_and_render():
		hud.status = "NO ROUTE. PRESS G TO RETRY."
		hud.queue_redraw()
		return
	keys.clear()
	for child in $Relics.get_children():
		$Relics.remove_child(child)
		child.queue_free()
	var grid := EdgarLayoutGrid.from_layout(edgar_renderer.layout, edgar_renderer.cell_offset())
	var box := grid.bounds
	bounds = Rect2(Vector2(box.position) * TILE, Vector2(box.size) * TILE)
	spawn = _landing(box.position.x + 1, box)
	player.place(spawn, edgar_renderer.ladders)
	if survey:
		survey.rebuild(terrain, edgar_renderer.ladders, bounds)
		survey.track(player.position - Vector2(0, 39))
	for cell in edgar_renderer.keys:
		var key := Relic.new()
		key.position = terrain.map_to_local(cell) + Vector2(0, TILE * 0.5)
		key.height = 80
		keys.append(key)
		$Relics.add_child(key)
	gate = Relic.new()
	gate.gate = true
	gate.position = _landing(box.end.x - 2, box)
	gate.height = 156
	$Relics.add_child(gate)
	_mark_survey()
	_present_terrain()
	_floor_y = spawn.y
	hud.map_seed = value
	hud.count = 0
	hud.total = keys.size()
	hud.won = false
	hud.status = ""
	hud.queue_redraw()
	_look = 1.0
	_pressed = false
	_frame(1.0)


func _present_terrain() -> void:
	dressing.build(edgar_renderer, terrain, page == 5, spawn)
	$Masonry.read(terrain, page == 5)


func _mark_survey() -> void:
	if survey:
		var marks := PackedVector2Array()
		for key in keys:
			if key.visible:
				marks.append(key.position)
		survey.mark(marks, gate.position)


func _landing(x: int, box: Rect2i) -> Vector2:
	for y in range(box.position.y, box.end.y):
		if terrain.get_cell_source_id(Vector2i(x, y)) >= 0:
			return Vector2(x + 0.5, y) * TILE
	return Vector2.INF


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu or not event is InputEventKey or event.echo or not event.pressed:
		return
	match event.keycode:
		KEY_G: _generate((edgar_renderer.seed + 1) % 10000)
		KEY_R: _generate(edgar_renderer.seed)
		KEY_M: overview = not overview
		KEY_V: _chart_open = not _chart_open
		KEY_SPACE: _pressed = true


func _physics_process(delta: float) -> void:
	if hud.menu or hud.won or not gate:
		_pressed = false
		return
	var axis := Vector2(
		int(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - int(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)),
		int(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - int(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)))
	drive(delta, axis, _pressed, Input.is_key_pressed(KEY_SPACE))
	_pressed = false


func drive(delta: float, axis: Vector2, jump: bool, held: bool) -> void:
	player.drive(delta, axis, jump, held)
	player.position.x = clampf(player.position.x, bounds.position.x + 27, bounds.end.x - 27)
	if player.position.y > bounds.end.y + TILE * 2:
		player.place(spawn, edgar_renderer.ladders)
	if survey:
		survey.track(player.position - Vector2(0, 39))
	if player.is_on_floor() or player.climbing:
		_floor_y = player.position.y
	else:
		_floor_y = clampf(_floor_y, player.position.y - 110, player.position.y + 143)
	if axis.x:
		_look = lerpf(_look, signf(axis.x), 1 - exp(-delta * 3.0))
	for key in keys:
		if not key.visible:
			continue
		var diff: Vector2 = key.position - player.position
		if absf(diff.x) < 47 and diff.y >= -9 and diff.y < 87:
			key.collect()
			_mark_survey()
			hud.count += 1
			$Chimes.pickup(hud.count, keys.size())
			gate.unlocked = hud.count == keys.size()
			hud.queue_redraw()
	if gate.unlocked and player.position.distance_to(gate.position) < 54:
		hud.won = true
		hud.queue_redraw()


func _process(delta: float) -> void:
	if survey:
		survey.visible = _chart_open and not overview and not hud.menu
	if gate:
		_frame(1.0 - exp(-delta * 7.5))


func _frame(weight: float) -> void:
	var ratio := Vector2(1160, 490) / bounds.size
	var zoom := minf(ratio.x, ratio.y) if overview else 0.78
	var focus := bounds.get_center()
	if not overview:
		focus = Vector2(player.position.x, _floor_y) + Vector2(4 * _look, -3.2) * TILE
		focus.x = clampf(focus.x, bounds.position.x + 10.6 * TILE, bounds.end.x - 10.6 * TILE)
	camera.zoom = camera.zoom.lerp(Vector2.ONE * zoom, weight)
	camera.position = camera.position.lerp(focus, weight)
	sky.scroll = camera.position.x * 0.07
