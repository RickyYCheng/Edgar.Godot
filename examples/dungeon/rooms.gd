# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Vault := preload("vault.gd")
const Stonework := preload("stonework.gd")
const Relic := preload("../shared/relic.gd")
const PAYLOAD := preload("../loadable/payload.tscn")

var chunks: Dictionary[String, LoadableEdgarRenderer2D] = {}
var relics: Dictionary[String, Relic] = {}
var vault: Vault


func build(model: Vault, renderer: EdgarRenderer2D, streamed: bool) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	chunks.clear()
	relics.clear()
	vault = model
	if not streamed:
		_decorate(self, vault.centers.keys())
		return
	for id in vault.centers:
		var room := vault.floor_map.rooms[id]
		var rect := EdgarRoomTransform2D.bounds(room.outline, room.position)
		var chunk := LoadableEdgarRenderer2D.new()
		chunk.name = id
		chunk.payload_scene = PAYLOAD
		chunk.layout = {"rooms": [room]}
		chunk.anchor_offset = renderer.anchor_offset
		chunk.bounds = Rect2((rect.position + renderer.cell_offset()) * Vault.TILE, rect.size * Vault.TILE)
		chunk.preload_margin = 7 * Vault.TILE
		chunk.unload_margin = 2 * Vault.TILE
		chunk.content_loaded.connect(_mounted.bind(id))
		chunk.content_unloaded.connect(func(): relics.erase(id))
		add_child(chunk)
		chunks[id] = chunk


func refresh(points: PackedVector2Array) -> int:
	var loaded := 0
	for chunk in chunks.values():
		chunk.refresh_for_positions(points)
		if chunk.is_loaded():
			loaded += 1
	return loaded


func _mounted(payload: Node, id: String) -> void:
	_decorate(payload, [id])


func _decorate(parent: Node, ids: Array[String]) -> void:
	var art := Stonework.new()
	art.vault = vault
	art.rooms = ids
	parent.add_child(art)
	for id in ids:
		var cell := vault.centers[id]
		if not cell in vault.keys and cell != vault.exit:
			continue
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
