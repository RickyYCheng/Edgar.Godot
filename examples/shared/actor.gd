# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Shared foot-origin actor. Both controllers pass actual displacement in
## world pixels, so one stride covers the same distance in either game.

enum Motion { GROUND, AIR, LADDER }

const Ink := preload("ink.gd")
const DUST := preload("../art/dust.svg")
const FOOTFALL := 118.0
const SPEED := 424.0
const PARTS := preload("../art/stride.svg")
const BOOT := Rect2(208, 0, 40, 40)
const HAND := Rect2(256, 0, 32, 32)
const FIRE := Rect2(208, 48, 40, 40)

var guest := false
var height := 132.0
var face := 1
var stride := 0.0
var gait := 0.0
var squash := 0.0
var motion := Motion.GROUND
var _direction := Vector2.RIGHT
var _plant := Vector2.ZERO
var _puff := 1.0
var _clock := 0.0
var _impact := 0.0
var _origin := Vector2.ZERO
var _age := 1.0


func reset_pose() -> void:
	motion = Motion.GROUND
	_direction = Vector2.RIGHT
	_puff = 1.0
	_age = 1.0
	stride = 0.0
	gait = 0.0
	squash = 0.0
	face = 1
	queue_redraw()


func advance(travel: Vector2, delta: float, state := Motion.GROUND) -> void:
	if delta <= 0:
		return
	motion = state
	var distance := travel.length()
	if distance > 0.01:
		_direction = _direction.lerp(travel / distance, 1.0 - exp(-delta * 24.0))
		if absf(_direction.x) > 0.2:
			face = 1 if _direction.x > 0 else -1
	var effort := clampf(distance / (SPEED * delta), 0.0, 1.0)
	gait = move_toward(gait, effort, delta * 10.0)
	var previous := stride
	if motion != Motion.AIR:
		stride += distance * PI / FOOTFALL
	if _puff < 1.0:
		_plant -= travel
	if motion == Motion.GROUND and floori(previous / PI) != floori(stride / PI) and gait > 0.6:
		_plant = -_direction * 19.0
		_puff = 0.0
	if gait == 0.0:
		stride = 0.0


func kick_dust(strength: float) -> void:
	_origin = global_position
	_impact = strength
	_age = 0.0 if strength > 0 else 1.0
	queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_clock += delta
	squash = move_toward(squash, 0.0, delta * 1.8)
	_age = minf(1.0, _age + delta * 3.7)
	_puff = minf(1.0, _puff + delta * 4.8)
	queue_redraw()


func _draw() -> void:
	if _age < 1.0:
		_dust()
	if _puff < 1.0:
		_scuff()
	var unit := height / 112.0
	var base := Transform2D(0, Vector2(face, 1) * unit, 0, Vector2.ZERO)
	var side := absf(_direction.x)
	var swing := cos(stride) * gait
	var passing := sin(stride) * gait
	var rise := sin(stride) * passing
	if motion == Motion.AIR:
		swing = 0.78
		passing = 0.0
		rise = 0.0
	elif motion == Motion.GROUND:
		draw_set_transform(Vector2.ZERO, 0, Vector2(1, 0.23))
		draw_circle(Vector2.ZERO, height * (0.33 - 0.033 * rise), Color("36212e67"), true, -1, true)
	var lean := 0.055 * gait * side + 0.054 * passing + 0.016 * cos(_clock * 3.0)
	var hip := Vector2(3.5 * swing * (1.0 - side), -19.0 - 7.6 * rise + 2.2 * gait)
	var press := squash + 0.015 * sin(_clock * 3.8) + (gait - 2 * rise) * 0.019
	var coat := base * Transform2D(lean, Vector2(1 + press, 1 - press), 0, hip)
	_feet(base, hip, side, swing, passing)
	_body(coat, side, swing, passing)


func _feet(base: Transform2D, hip: Vector2, side: float, swing: float, passing: float) -> void:
	for leg: int in [-1, 1]:
		var reach := swing * leg
		var lift := maxf(0.0, -passing * leg)
		var sole := Vector2(leg * 13 * (1.0 - gait * side) + side * (22 * reach - 7 * lift),
			-12 * lift + reach * _direction.y * 5)
		if motion == Motion.AIR:
			sole = Vector2(leg * 20, -6 + leg * 4)
		elif motion == Motion.LADDER:
			sole = Vector2(leg * 14, -4 - reach * 10)
		draw_set_transform_matrix(base)
		draw_line(hip + Vector2(leg * 11, 0), sole - Vector2(0, 8), Ink.INK, 10.5, true)
		_part(base, BOOT, Vector2(15, 29), sole, lift * 0.46 - reach * 0.14, Vector2(0.89, 1))


func _body(coat: Transform2D, side: float, swing: float, passing: float) -> void:
	var tail := Rect2(72 if guest else 0, 112, 64, 40)
	var flutter := gait * (0.22 * sin(stride * 2 - 0.5) + 0.28 * _direction.y)
	_part(coat, tail, Vector2(56, 19), Vector2(-21, -12), flutter, Vector2(0.55 + gait * 0.53, 1))
	_part(coat, Rect2(104 if guest else 0, 0, 96, 104), Vector2(48, 88), Vector2.ZERO)
	for arm: int in [-1, 1]:
		var reach := -swing * arm
		var hand := Vector2(arm * (23 + gait * 3) + 10 * reach * side, -3 - reach * 7)
		if motion == Motion.AIR:
			hand = Vector2(arm * 33, -15 + arm * 5)
		elif motion == Motion.LADDER:
			hand = Vector2(arm * 25, -16 - 14 * reach)
		draw_set_transform_matrix(coat)
		draw_line(Vector2(arm * 21, -7), hand, Ink.INK, 8, true)
		_part(coat, HAND, Vector2(16, 16), hand, arm * 0.18 - swing * 0.5)

	if not guest:
		var wick := Vector2(-2, -63)
		var tilt := -0.41 * side * gait + 0.10 * sin(_clock * 8.0) - passing * 0.12
		_part(coat, FIRE, Vector2(20, 31), wick, tilt, Vector2(1, 1.0 + 0.07 * sin(_clock * 11)))
		draw_set_transform(Vector2.ZERO)
		_embers(coat * (wick + Vector2(0, -16).rotated(tilt)))


func _part(parent: Transform2D, region: Rect2, pivot: Vector2, at: Vector2,
		angle := 0.0, stretch := Vector2.ONE) -> void:
	draw_set_transform_matrix(parent * Transform2D(angle, stretch, 0, at))
	var factor := PARTS.get_width() / 320.0
	draw_texture_rect_region(PARTS, Rect2(-pivot, region.size), Rect2(region.position * factor, region.size * factor))


func _scuff() -> void:
	var fade := 1.0 - _puff
	for i: int in [-1, 1]:
		var at := _plant + _direction.orthogonal() * (7.0 + _puff * 15.0) * i
		Ink.stamp(self, DUST, at, 4.0 + fade * 11.0, i * 0.22, Color(1, 1, 1, fade * 0.76), i > 0)


func _embers(flame: Vector2) -> void:
	for i in 3:
		var age := fposmod(_clock * 1.27 + i * 0.31, 1.0)
		var drift := Vector2(sin(_clock * 6 + i * 5.1) * 0.088, -0.25 * age)
		draw_circle(flame + drift * height, height * (1.0 - age) * 0.024,
			Ink.GOLD if i < 2 else Ink.VERMILION, true, -1, true)


func _dust() -> void:
	var start := to_local(_origin)
	var spread := (1.0 - (1.0 - _age) ** 2) * _impact
	var size := height * 0.28 * _impact * (1.0 - _age ** 2)
	for side in [-1, 1]:
		var at := start + Vector2(side * (0.23 + spread * 0.55), -0.09 - 0.09 * _age) * height
		Ink.stamp(self, DUST, at, size, side * _age * 0.3, Color.WHITE, side > 0)
		var tip := at + Vector2(side * size * 0.56, -size * 0.86)
		draw_line(tip, tip + Vector2(side, -0.62) * size * 0.47, Ink.BONE, size * 0.14, true)
