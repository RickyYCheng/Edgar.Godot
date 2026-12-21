# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Vault := preload("vault.gd")
const Stonework := preload("stonework.gd")
const Relic := preload("../shared/relic.gd")
const PAYLOAD := preload("../loadable/payload.tscn")

var chunks: Dictionary[String, EdgarLoadableRenderer2D] = {}
var relics: Dictionary[String, Relic] = {}
var vault: Vault
var _cells: Dictionary[String, Array] = {}


func build(model: Vault, renderer: EdgarRenderer2D, streamed: bool) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	chunks.clear()
	relics.clear()
	vault = model
	_cells.clear()
	for id in vault.centers:
		_cells[id] = [] as Array[Vector2i]
	for cell in vault.floor_map.cells:
		_cells[vault.floor_map.cells[cell]].append(cell)
	for id in vault.centers:
		if not streamed:
			_decorate(self, id)
			continue
		var room := vault.floor_map.rooms[id]
		var rect := EdgarRoomTransform2D.bounds(room.outline, room.position)
		var chunk := EdgarLoadableRenderer2D.new()
		chunk.name = id
		chunk.payload_scene = PAYLOAD
		chunk.layout = {"rooms": [room]}
		chunk.anchor_offset = renderer.anchor_offset
		chunk.bounds = Rect2((rect.position + renderer.cell_offset()) * Vault.TILE, rect.size * Vault.TILE)
		chunk.preload_margin = 7 * Vault.TILE
		chunk.unload_margin = 2 * Vault.TILE
		chunk.content_loaded.connect(_decorate.bind(id))
		chunk.content_unloaded.connect(func(): relics.erase(id))
		add_child(chunk)
		chunks[id] = chunk


func refresh(points: PackedVector2Array) -> Dictionary:
	var loaded := {}
	for id in chunks:
		var chunk := chunks[id]
		chunk.refresh_for_positions(points)
		if chunk.is_loaded():
			loaded[id] = true
	return loaded


func _decorate(parent: Node, id: String) -> void:
	parent.add_child(Stonework.new(vault, id, _cells[id]))
	var cell := vault.centers[id]
	if not cell in vault.keys and cell != vault.exit:
		return
	var relic := Relic.new()
	relic.gate = cell == vault.exit
	relic.height = 188.0 if relic.gate else 118.0
	relic.position = Vault.pixel(cell) + Vector2(0, 53)
	relic.unlocked = not vault.locked()
	relic.visible = relic.gate or not (vault.collected & (1 << vault.keys.find(cell)))
	parent.add_child(relic)
	relics[id] = relic


func update_keys() -> void:
	for id in relics:
		var relic := relics[id]
		if relic.gate:
			relic.unlocked = not vault.locked()
		else:
			var i := vault.keys.find(vault.centers[id])
			if relic.visible and vault.collected & (1 << i):
				relic.collect()
