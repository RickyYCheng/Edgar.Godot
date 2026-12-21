# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Ink := preload("../shared/ink.gd")
const Vault := preload("vault.gd")

var route: Array[Vector2i] = []


func _draw() -> void:
	if route.is_empty():
		return
	for point in route:
		draw_circle(Vault.pixel(point), 7.1, Color("ad352db0"), true, -1, true)
	var goal := Vault.pixel(route[-1])
	for dir in [Vector2(17, 20), Vector2(-16, 18)]:
		draw_line(goal - dir, goal + dir, Color("bc352c"), 10, true)
