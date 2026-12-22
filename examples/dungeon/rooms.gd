# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Vault := preload("vault.gd")
const Stonework := preload("stonework.gd")
const Relic := preload("../shared/relic.gd")
const PAYLOAD := preload("../loadable/payload.tscn")

@export_range(0, 60, 0.1, "or_greater", "suffix:s") var unload_delay := 1.25

var active := {}
var chunks: Dictionary[String, EdgarLoadableRenderer2D] = {}
var relics: Dictionary[String, Relic] = {}
var vault: Vault
var _cells: Dictionary[String, Array] = {}


func build(model: Vault, renderer: EdgarRenderer2D, streamed: bool) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	active.clear()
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
		chunk.preload_margin = Vault.TILE * 0.5
		chunk.unload_margin = Vault.TILE * 0.5
		chunk.unload_delay = unload_delay
		chunk.content_loaded.connect(_load_room.bind(id))
		chunk.content_unloaded.connect(_unload_room.bind(id))
		add_child(chunk)
		chunks[id] = chunk


func refresh(points: PackedVector2Array, regions: Array[Rect2]) -> void:
	for chunk in chunks.values():
		chunk.refresh_for_positions(points, regions)


func _load_room(parent: Node, id: String) -> void:
	active[id] = true
	_decorate(parent, id)


func _unload_room(id: String) -> void:
	active.erase(id)
	relics.erase(id)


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
