# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Static ink over the generated TileMapLayer. A streamed instance owns only
## the walls and furniture of its own room.

const Ink := preload("../shared/ink.gd")
const Vault := preload("vault.gd")
const URN := preload("../art/urn.svg")
const TORCH := preload("../art/torch.svg")
const BONES := preload("../art/bones.svg")
const SKULL := preload("../art/skull.svg")
const BOOKS := preload("../art/books.svg")
const ANVIL := preload("../art/anvil.svg")
const CRYSTAL := preload("../art/crystal.svg")
const CANDLES := preload("../art/sconce.svg")
const OBELISK := preload("../art/obelisk.svg")
const IVY := preload("../art/ivy.svg")
const MUSHROOM := preload("../art/toadstools.svg")
const BANNER := preload("../art/banner.svg")

const FURNITURE := {
	"Entry": [URN, BANNER, MUSHROOM, IVY],
	"Gallery": [OBELISK, OBELISK, URN, IVY],
	"Library": [BOOKS, CANDLES, IVY, BOOKS],
	"Forge": [ANVIL, TORCH, BONES, URN],
	"Crypt": [SKULL, CANDLES, BONES, SKULL],
	"Vault": [BANNER, BANNER, TORCH, TORCH],
	"Shrine": [CRYSTAL, OBELISK, CRYSTAL, MUSHROOM],
}

var vault: Vault
var rooms: Array[String] = []


func _draw() -> void:
	if not vault:
		return
	var floor_map := vault.floor_map
	var edges := []
	var doors := []
	for cell in floor_map.cells:
		var id := floor_map.room_at(cell)
		if id not in rooms:
			continue
		var p := Vault.pixel(cell)
		var corridor: bool = floor_map.rooms[id].is_corridor
		for dir: Vector2i in EdgarLayoutGrid.STEPS:
			var n := Vector2(dir)
			var origin := p + n * 32
			if not floor_map.can_step(cell, cell + dir):
				edges.append([origin, n, hash(cell + dir) % 19, corridor])
			elif not corridor and floor_map.room_at(cell + dir) != id:
				doors.append([origin, n])
	# Several passes share the same contour. Drawing all shadows first keeps
	# inside corners solid and leaves the full width of the doorway open.
	for edge in edges:
		_shadow(edge[0], edge[1], edge[2])
	for edge in edges:
		_stone(edge[0], edge[1], edge[2], edge[3])
	for edge in edges:
		_lip(edge[0], edge[1], edge[2])
	for door in doors:
		_threshold(door[0], door[1])
	for id in rooms:
		if id in FURNITURE:
			_furnish(id, Vault.pixel(vault.centers[id]))


func _shadow(p: Vector2, n: Vector2, noise: int) -> void:
	var t := n.orthogonal()
	var mid := p + n * 15 + Vector2(4, 10)
	for i in 4:
		var a := mid + t * (i * 17 - 24) + n * 21
		var b := a + n * (16 + (i * 5 + noise) % 17) + t * 16
		draw_line(a, b, Color("131119"), 5.8, true)
	draw_line(mid - t * 44, mid + t * 44, Color("121015"), 42, true)
	draw_line(p - t * 40 + n * 9, p + t * 40 + n * 9, Ink.INK, 39, true)
	# A narrow wash falls onto the inside of the stone.
	draw_line(p - t * 32 - n * 8, p + t * 32 - n * 8, Color("6c433a42"), 18 + noise * 0.3, true)


func _stone(p: Vector2, n: Vector2, noise: int, corridor: bool) -> void:
	var t := n.orthogonal()
	var a := p - t * 31
	var b := p + t * 31
	var depth := 20.0 + float(noise % 7)
	var far_a := a + n * depth + t * (noise % 5)
	var far_b := b + n * (depth + 3.0)
	var points := PackedVector2Array([a, far_a, p + n * depth, far_b - t * 5, b + n * 8, b])
	var stone := [Color("958474"), Color("897c76"), Color("a49582")][noise % 3] as Color
	draw_colored_polygon(points, stone.darkened(0.12) if corridor else stone)
	draw_line(a + n * 4, b + n * 5, Color("ead8ad"), 4.3, true)
	draw_line(a + n * 5, far_a + n * 2, Ink.INK, 4, true)
	if noise % 3 == 0:
		draw_line(p + n * 12 + t * 6, p + n * 11 + t * 18, Color("55494a"), 3.5, true)
	elif noise % 4 == 0:
		draw_line(p + n * 20, p + n * 12 + t * 5, Color("55494a"), 4, true)


func _lip(p: Vector2, n: Vector2, noise: int) -> void:
	var t := n.orthogonal()
	var line := PackedVector2Array([p - t * 35, p - t * 7 + n * (noise % 5 - 2), p + t * 35])
	draw_polyline(line, Ink.INK, 8 + noise % 3, true)
	if noise % 6 == 2:
		draw_line(p - n * 8 - t * 14, p - n * 5 + t * 19, Color("604a40"), 2.3, true)


func _threshold(p: Vector2, n: Vector2) -> void:
	var t := n.orthogonal()
	draw_line(p - t * 32, p + t * 32, Ink.INK, 24, true)
	draw_line(p - t * 31 + n * 2, p + t * 31 + n, Color("b87c50"), 14, true)
	draw_line(p - t * 26 + n * 6, p + t * 24 + n * 5, Color("f8c880"), 2.7, true)
	draw_circle(p - t * 20, 3.9, Ink.INK, true, -1, true)


func _furnish(id: String, p: Vector2) -> void:
	var items: Array = FURNITURE[id]
	if id in ["Gallery", "Shrine", "Vault"]:
		_carpet(p, id)
	elif id == "Crypt":
		Ink.stamp(self, BONES, p, 140, -0.3, Color("86746b68"))
		Ink.stamp(self, SKULL, p + Vector2(0, -45), 118, 0.19, Color("86746b80"))
	elif id == "Entry":
		_stairs(p + Vector2(-63, 61))
	for i in 4:
		var side := (i % 2) * 2 - 1
		var at := p + Vector2(side * 128, -128 if i < 2 else 146)
		var item: Texture2D = items[i]
		var h := 104.0 if i < 2 else 76.0
		if item == OBELISK or item == BANNER:
			h += 32
		elif item == BONES or item == ANVIL or item == BOOKS:
			h -= 16
		if item == IVY:
			at += Vector2(side * 29, 15)
			Ink.stamp(self, item, at, 137, PI * 0.5 * (1 - side), Color.WHITE, side > 0)
			continue
		var rotation := side * (0.075 if i < 2 else 0.16)
		var shift := Vector2(0, -h * 0.16)
		Ink.stamp(self, item, at + shift + Vector2(7, 11), h, rotation, Color("38242851"), side < 0)
		Ink.stamp(self, item, at + shift, h, rotation, Color.WHITE, side < 0)


func _carpet(p: Vector2, id: String) -> void:
	var tint := Color("397f73") if id == "Shrine" else Color("bd4938")
	var ring := PackedVector2Array()
	for i in 32:
		var direction := Vector2.from_angle(i * TAU / 32)
		var radius := 106 + sin(i * 15.3) * 3
		ring.append(p + direction * radius)
		draw_line(p + direction * radius, p + direction * (radius + 10), Color("8a593c"), 6, true)
	draw_colored_polygon(ring, tint)
	ring.append(ring[0])
	draw_polyline(ring, Color("562c32"), 6, true)
	draw_arc(p, 88, 0.03, TAU, 30, Color("e8ba73"), 6, true)
	for i in 12:
		var dir := Vector2.from_angle(i * PI / 6)
		draw_circle(p + dir * 70, 5, Color("e2aa62"), true, -1, true)
	Ink.star(self, p, 64, Ink.GOLD)


func _stairs(p: Vector2) -> void:
	for i in 4:
		var start := p + Vector2(-39 + i * 6, i * 20 - 25)
		draw_line(start, start + Vector2(111 - i * 11, 3), Color("826e61"), 11, true)
		draw_line(start + Vector2(0, -7), start + Vector2(111 - i * 11, -5), Color("fff0ca"), 4, true)
