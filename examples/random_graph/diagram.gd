# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Vault := preload("../dungeon/vault.gd")
const Ink := preload("../shared/ink.gd")
const KEY := preload("../art/key.svg")
const GATE := preload("../art/gate.svg")
const EXIT := preload("../art/exit.svg")
const WARDEN := preload("../art/warden.svg")

var vault: Vault


func _draw() -> void:
	if not vault:
		return
	for id in vault.centers:
		var room := vault.floor_map.rooms[id]
		if room.is_corridor:
			var a := Vault.pixel(vault.centers[room.doors[0].to_room])
			var b := Vault.pixel(vault.centers[room.doors[1].to_room])
			var t := (a - b).normalized().orthogonal()
			draw_line(a, b, Ink.INK, 66, true)
			draw_line(a, b, Color("95785b"), 46, true)
			draw_dashed_line(a, b, Ink.BONE, 9, 29, true, true)
			Ink.write(self, id.get_slice(" ", 1), (a + b) / 2 + t * 94 - Vector2(0, 19),
				40, Ink.GOLD, 0.5)
	for id in vault.centers:
		if not vault.floor_map.rooms[id].is_corridor:
			_card(id)


func _card(id: String) -> void:
	var center := Vault.pixel(vault.centers[id])
	var corners := PackedVector2Array([Vector2(-220, -158), Vector2(-7, -170),
		Vector2(217, -156), Vector2(221, 156), Vector2(4, 169), Vector2(-228, 156)])
	var points := Transform2D(0, center) * corners
	var color := Color("ffcf75") if id == "Vault" else Ink.MINT if id == "Entry" else Ink.BONE
	draw_colored_polygon(Transform2D(0, Vector2(12, 15)) * points, Ink.INK)
	draw_colored_polygon(points, color)
	points.append(points[0])
	draw_polyline(points, Ink.INK, 15, true)
	Ink.write(self, id.to_upper(), center + Vector2(0, 70), 46, Ink.INK, 0.5, 0.2)
	var index := vault.keys.find(vault.centers[id])
	if id == "Vault":
		Ink.stamp(self, GATE if vault.locked() else EXIT, center - Vector2(0, 46), 172)
	elif index >= 0 and not (vault.collected & (1 << index)):
		Ink.stamp(self, KEY, center - Vector2(0, 44), 151)
	elif id != "Entry":
		Ink.stamp(self, WARDEN, center - Vector2(0, 37), 147, -0.08, Color("9b827f9a"))
