# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## The empty space between rooms belongs to the same sheet of paper.

const Ink := preload("../shared/ink.gd")
const Vault := preload("vault.gd")
const WARDEN := preload("../art/warden.svg")
const BAT := preload("../art/bat.svg")
const CHAIN := preload("../art/chain.svg")
const WEB := preload("../art/web.svg")

var vault: Vault
var loaded := {}
var show_unloaded := false
var overview := false


func _draw() -> void:
	if not vault:
		return
	if show_unloaded:
		_plans()
	if overview:
		_emblem()
	for id in vault.centers:
		var center := vault.centers[id]
		if id.begins_with("Hall") or (show_unloaded and not loaded.has(id)):
			continue
		var p := Vault.pixel(center)
		match id:
			"Crypt":
				Ink.stamp(self, BAT, p + Vector2(239, 229), 124, -0.36)
				Ink.stamp(self, BAT, p + Vector2(399, 345), 71, 0.4)
			"Gallery":
				Ink.stamp(self, CHAIN, p + Vector2(224, 399), 208, -0.06)
			"Forge":
				Ink.stamp(self, CHAIN, p + Vector2(-122, 379), 175, 0.12)
			"Vault":
				Ink.stamp(self, CHAIN, p + Vector2(109, 447), 324, -0.04)
				Ink.stamp(self, CHAIN, p + Vector2(176, 372), 173, 0.06)
			"Library":
				Ink.stamp(self, WEB, p + Vector2(-395, -395), 186, PI, Color("c5ab8982"))


func _plans() -> void:
	for id in vault.centers:
		if loaded.has(id):
			continue
		var room := vault.floor_map.rooms[id]
		var local := EdgarRoomTransform2D.bounds(room.outline).get_center()
		var base := Vector2(vault.centers[id] - local) * Vault.TILE
		var points := PackedVector2Array()
		for point in room.outline:
			points.append(base + point * Vault.TILE)
		draw_colored_polygon(points, Color("c2aa903d"))
		points.append(points[0])
		for i in points.size() - 1:
			draw_dashed_line(points[i], points[i + 1], Ink.FAINT, 6, 23, true, true)
		if not room.is_corridor:
			Ink.write(self, id.to_upper(), Vault.pixel(vault.centers[id]) - Vector2(0, 12), 24, Ink.BONE, 0.5)


func _emblem() -> void:
	var p := vault.entry + Vector2i.UP * 14
	if not vault.floor_map.bounds.has_point(p):
		return
	for center: Vector2i in vault.centers.values():
		if center.distance_squared_to(p) < 121:
			return
	var pos := Vault.pixel(p)
	Ink.stamp(self, WARDEN, pos - Vector2(0, 33), 488, -0.065)
	var at := pos + Vector2(0, 304)
	var message := "FIND %d KEYS" % vault.keys.size() if vault.locked() else "TO THE VAULT"
	if vault.escaped:
		message = "FREE AT LAST"
	Ink.write(self, message, at, 42, Ink.BONE, 0.5)
	Ink.star(self, at + Vector2(-292, 8), 36)
	Ink.star(self, at + Vector2(281, 26), 26)
	draw_polyline(PackedVector2Array([at + Vector2(-35, 95), at + Vector2(-4, 129),
		at + Vector2(28, 103)]), Ink.VERMILION, 14, true)
