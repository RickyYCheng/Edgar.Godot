# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Only the authority has a patrol route. Replicas animate between the last
## two cells and can disappear without changing the authoritative patrol.

signal moved(previous: Vector2i)

const Ink := preload("../shared/ink.gd")
const Vault := preload("../shared/dungeon/vault.gd")
const BODY := preload("../shared/art/bat_body.svg")
const WING := preload("../shared/art/bat_wing.svg")
const STEP := 0.52
const MAX_HEALTH := 2

@export var generation := 0
@export var cell := Vector2i.ZERO:
	set(value):
		if cell != value:
			var previous := cell
			cell = value
			moved.emit(previous)
@export var health := MAX_HEALTH:
	set(value):
		if value < health and is_node_ready():
			_hurt = 1.0
		health = value

var route: Array[Vector2i] = []
var can_draw: Callable
var _index := 0
var _direction := 1
var _elapsed := 0.0
var _time := 0.0
var _hurt := 0.0


func _ready() -> void:
	visible = false
	position = Vault.pixel(cell)
	set_physics_process(not route.is_empty())


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < STEP:
		return
	_elapsed -= STEP
	if _index == route.size() - 1:
		_direction = -1
	elif _index == 0:
		_direction = 1
	_index += _direction
	cell = route[_index]


func _process(delta: float) -> void:
	_time += delta
	_hurt = maxf(0.0, _hurt - 3.8 * delta)
	var to := Vault.pixel(cell)
	var distance := position.distance_to(to)
	var step := maxf(Vault.TILE, distance) * delta / STEP
	position = position.move_toward(to, step) if distance < 2 * Vault.TILE else to
	var at := Vector2i((position / Vault.TILE).floor())
	visible = can_draw.is_valid() and can_draw.call(at, generation)
	if not visible:
		return
	queue_redraw()


func _draw() -> void:
	var beat := sin(_time * 11.0) * (0.65 + 0.35 * sin(_time * 2.7))
	var bob := 3.5 * sin(_time * 3.1) - 1.8 * beat
	var at := Vector2(0, -14 + bob - 10 * _hurt)
	draw_set_transform(Vector2(0, 19), 0, Vector2(1, 0.3))
	Ink.dot(self, Vector2.ZERO, 24 + bob * 0.4, Color(Ink.INK, 0.38))
	var tint := Color.WHITE.lerp(Color(3.0, 1.75, 1.1), _hurt)
	var size := 0.72 + 0.15 * _hurt
	for side in [-1, 1]:
		draw_set_transform(at + Vector2(10 * side, 0), -side * (0.20 + 0.56 * beat), Vector2(side, 1) * size)
		draw_texture_rect(WING, Rect2(-4, -31, 70, 49), false, tint)
	draw_set_transform(at, 0.09 * sin(_time * 2), Vector2.ONE * size)
	draw_texture_rect(BODY, Rect2(-25, -27, 50, 55), false, tint)
	draw_set_transform(Vector2.ZERO)
	for i in MAX_HEALTH:
		var p := at + Vector2(13 * i - 6.5, -30)
		Ink.dot(self, p, 6.3, Ink.INK)
		if i < health:
			Ink.dot(self, p, 3.9, Ink.VERMILION)
	if _hurt > 0:
		for i in 5:
			Ink.star(self, at + Vector2.from_angle(i * TAU / 5.0) * (58 - 23 * _hurt), 15 * _hurt)
