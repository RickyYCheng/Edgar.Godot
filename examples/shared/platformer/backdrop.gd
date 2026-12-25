# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Ink := preload("../ink.gd")
const MOON := preload("../art/moon.svg")
const CLOUD := preload("../art/cloud.svg")
const ROOFS := preload("../art/roofs.svg")
const MINE := preload("../art/pit.svg")
const BAT := preload("../art/bat.svg")
const BODY := preload("../art/bat_body.svg")
const WING := preload("../art/bat_wing.svg")
const BAT_SCALES := [0.37, 0.255, 0.305]
const CHAIN := preload("../art/chain.svg")
const WEB := preload("../art/web.svg")
const BELL := preload("../art/bell.svg")

var scroll := 0.0
@export var mine := false
var _frame := 0
var _time := 0.0
var _last_scroll := INF
var _sky := GradientTexture2D.new()
@onready var _flock := Node2D.new()
var _specks := PackedVector2Array()


func _ready() -> void:
	add_child(_flock)
	_flock.draw.connect(_bats)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3731
	for i in 175:
		_specks.append(Vector2(rng.randf_range(0, 1280), rng.randf_range(0, 640)))


func _process(delta: float) -> void:
	_time += delta
	if not mine:
		_flock.queue_redraw()
	var tick := floori(_time * 12)
	if tick == _frame and absf(_last_scroll - scroll) < 0.7:
		return
	_frame = tick
	_last_scroll = scroll
	queue_redraw()


func _draw() -> void:
	if not _sky.gradient:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0, 0.43, 0.77, 1.0])
		gradient.colors = PackedColorArray([Color("211e2f"), Color("365567"), Color("81aaa1"), Color("344350")])
		if mine:
			gradient.colors = PackedColorArray([Color("39222b"), Color("a55740"), Color("ffb64b"), Color("854a37")])
		_sky.gradient = gradient
		_sky.fill_to = Vector2.DOWN
		_sky.height = 512
		_sky.width = 8
	draw_texture_rect(_sky, Rect2(0, 0, 1280, 720), false)
	var time := _frame / 12.0
	if mine:
		_cavern(time)
	else:
		_town(time)
	for i in _specks.size():
		var p := _specks[i]
		p.x = wrapf(p.x - scroll * 0.35 + sin(time * 0.6 + i) * 2, 0, 1280)
		p.y = wrapf(p.y - time * (9 if mine else 0), 0, 640)
		var color := Color("ffba6180") if mine else Color("ffeabcad")
		if i % 17 == 0:
			Ink.star(self, p, 5.8 + 2.3 * sin(i * 7 + time * 3), color)
		else:
			draw_line(p, p + Vector2(1.4, i % 4), color, 1.6 if i % 3 else 2.2, true)


func _town(time: float) -> void:
	var at := Vector2(275 - scroll * 0.19, 208)
	for i in 3:
		draw_arc(at, 113 + i * 7, 0.0, TAU, 60, Color("f9d4851d"), 3, true)
	Ink.stamp(self, MOON, at, 201, -0.14)
	Ink.star(self, at + Vector2(49, -36), 21, Ink.GOLD)
	Ink.star(self, at + Vector2(81, -5), 9, Ink.BONE)
	for i in 4:
		var p := Vector2(wrapf([52, 467, 850, 1320][i] - scroll * 0.24 + time * 5, -250, 1600),
			[267, 352, 91, 287][i])
		Ink.stamp(self, CLOUD, p, [72, 95, 61, 90][i], 0, Color("e8d5c572"))
	var x := wrapf(-85 - scroll * 0.8, -940, 0)
	for i in 3:
		Ink.stamp(self, ROOFS, Vector2(x + 470 + i * 940, 498), 390, 0, Color("b9c8c390"))
	draw_rect(Rect2(0, 689, 1280, 31), Color("243343"))
	var anchor := Vector2(742 - scroll * 0.29, 0)
	Ink.stamp(self, CHAIN, anchor + Vector2(0, 20), 139)
	Ink.stamp(self, BELL, anchor + Vector2(2, 118), 100, sin(time * 1.8) * 0.15)


# Keep the wings and glide smooth between the sky's 12 Hz redraws.
func _bats() -> void:
	if mine:
		return
	for i in 3:
		var t := _time + 1.39 * i
		var x := wrapf(494 + i * 73 - _time * (34 - i) - scroll * 0.51, -46, 1326)
		var y := 158.0 - i * 19 + 13.0 * sin(t * 0.76) + 3.0 * sin(t * 1.24)
		var beat := sin(0.82 * t) ** 4 * sin(t * 10.8)
		var at := Vector2(x, y + 1.15 * beat)
		var scale_factor: float = BAT_SCALES[i]
		var lift := 0.13 + 0.37 * beat + 0.07 * sin(t * 1.7)
		for side in [-1, 1]:
			var shoulder := at + Vector2(side * 11, 0) * scale_factor
			_flock.draw_set_transform(shoulder, -side * lift, Vector2(side, 1) * scale_factor)
			_flock.draw_texture_rect(WING, Rect2(-4, -31, 70, 49), false)
		_flock.draw_set_transform(at, -0.07, Vector2.ONE * scale_factor)
		_flock.draw_texture_rect(BODY, Rect2(-25, -27, 50, 55), false)
	_flock.draw_set_transform(Vector2.ZERO)


func _cavern(time: float) -> void:
	for i in range(-1, 2):
		var position := Vector2(640 - scroll * 0.34 + 1292 * i, 360)
		Ink.stamp(self, MINE, position, 832)
		Ink.stamp(self, WEB, position + Vector2(-445, -143), 235, -0.15, Color("d5b1935c"))
		for j in 2:
			var at := position + Vector2(-241 + j * 488, -298)
			Ink.stamp(self, CHAIN, at, 201 + 25 * j, 0.04 * sin(time + j), Color("956971a4"))
			Ink.stamp(self, BAT, at + Vector2(-20, 126 + 8 * cos(time * 3)), 40 + j * 5, 0.27, Color("ba8985b0"))
