# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Card locations come from the input graph. Only the numbered tags on
## the right depend on the placement chosen by the renderer.

const Vault := preload("../shared/dungeon/vault.gd")
const Generator := preload("route_generator.gd")
const Ink := preload("../shared/ink.gd")
const CARD := preload("room_card.svg")
const KEY := preload("../shared/art/key.svg")
const EXIT := preload("../shared/art/exit.svg")
const ART := {
	"Entry": preload("wick.svg"),
	"Gallery": preload("../shared/art/obelisk.svg"),
	"Library": preload("../shared/art/books.svg"),
	"Forge": preload("../shared/art/anvil.svg"),
	"Shrine": preload("../shared/art/crystal.svg"),
	"Crypt": preload("../shared/art/skull.svg"),
	"Vault": preload("../shared/art/gate.svg")
}

var cards: Dictionary[String, Vector2] = {}
var placement := Transform2D.IDENTITY
var _links: Array[Array]
var _vault: Vault
var _here := ""
var _collected := 0


func read(graph: Generator, model: Vault, transform_to_map: Transform2D) -> void:
	_vault = model
	_links = graph.links
	placement = transform_to_map
	cards.clear()
	var nodes: Dictionary = graph.level.get_meta("nodes")
	var width := float(nodes.Vault.position_offset.x)
	var bounds := Rect2()
	for id in nodes:
		var p: Dictionary = nodes[id].position_offset
		if not nodes[id].is_corridor_room:
			cards[id] = Vector2(p.x / width, float(p.y) / Generator.SPACING)
			bounds = bounds.expand(cards[id])
	var i := 0
	for id in cards:
		var point := cards[id] - Vector2(0, bounds.get_center().y)
		var bend := 38.0 if bounds.size.y == 0 else 7.0
		cards[id] = Vector2(82 + point.x * 458, 372 + point.y * 154 + sin(i * 2.6 + 0.7) * bend)
		i += 1
	locate(_vault.entry)
	queue_redraw()


func locate(at: Vector2i) -> void:
	var room := _vault.floor_map.room_at(at)
	if _here != room or _collected != _vault.collected:
		_here = room
		_collected = _vault.collected
		queue_redraw()


func room_at(point: Vector2) -> String:
	for id in cards:
		if Rect2(cards[id] - Vector2(46, 54), Vector2(92, 108)).has_point(point):
			return id
	return ""


func _draw() -> void:
	if not _vault:
		return
	_heading("ROOM LINKS", 311)
	_heading("GENERATED DUNGEON", 945)
	draw_dashed_line(Vector2(619, 148), Vector2(621, 331), Color("736052"), 2.2, 9, true, true)
	draw_dashed_line(Vector2(621, 401), Vector2(616, 588), Color("736052"), 2.2, 9, true, true)
	draw_polyline(PackedVector2Array([Vector2(596, 364), Vector2(633, 367), Vector2(623, 353),
		Vector2(641, 367), Vector2(620, 380)]), Ink.GOLD, 4.5, true)
	for i in _links.size():
		var a := cards[_links[i][0]]
		var b := cards[_links[i][1]]
		var active := _here == "Hall %d" % (i + 1)
		var cord := PackedVector2Array([a, a.lerp(b, 0.52) + Vector2(-2, 4), b])
		draw_polyline(cord, Ink.INK, 11, true)
		draw_polyline(cord, Ink.VERMILION if active else Color("af815e"), 6, true)
		draw_polyline(cord, Ink.GOLD if active else Color("f8d49c"), 2, true)
	var number := 1
	for id in cards:
		var center := cards[id]
		var angle := sin(2.2 * number) * 0.047
		var tint := Ink.MINT if id == "Entry" else Ink.GOLD if id == "Vault" else Color.WHITE
		Ink.stamp(self, CARD, center, 112, angle, tint)
		var icon: Texture2D = EXIT if id == "Vault" and not _vault.locked() else ART[id]
		Ink.stamp(self, icon, center - Vector2(0, 13), 46, -angle)
		Ink.write(self, id.to_upper(), center + Vector2(0, 18), 9.7, Ink.INK, 0.5, 0.2)
		var key := _vault.keys.find(_vault.centers[id])
		if key >= 0 and not (_collected & (1 << key)):
			Ink.stamp(self, KEY, center + Vector2(33, -40), 26, 0.13)
		_tag(center - Vector2(36, 41), number, id == _here)
		var corner := Vault.pixel(_vault.centers[id]) - Vector2(4.1, 4.1) * Vault.TILE
		_tag(placement * corner, number, id == _here)
		number += 1


func _heading(title: String, x: float) -> void:
	Ink.write(self, title, Vector2(x, 108), 16, Ink.BONE, 0.5)
	var w := Ink.width(title, 16) * 0.52
	draw_line(Vector2(x - w, 136), Vector2(x + w, 133), Color("bc7048"), 2.6, true)
	Ink.star(self, Vector2(x - w - 20, 114), 8)
	Ink.star(self, Vector2(x + w + 19, 117), 6)


func _tag(at: Vector2, number: int, active: bool) -> void:
	draw_circle(at + Vector2(1, 1), 14.2, Ink.INK, true, -1, true)
	draw_circle(at, 12, Ink.VERMILION if active else Ink.INK, true, -1, true)
	draw_arc(at, 12, 0.1, TAU + 0.08, 16, Ink.GOLD if active else Ink.FAINT, 1.8, true)
	Ink.write(self, str(number), at - Vector2(0, 5.2), 10.5, Ink.BONE, 0.5, 0.206)
