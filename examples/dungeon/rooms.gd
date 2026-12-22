# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

signal active_changed

const Vault := preload("vault.gd")
const Stonework := preload("stonework.gd")
const Relic := preload("../shared/relic.gd")
const PAYLOAD := preload("../loadable/payload.tscn")
const StreamPolicy := preload("../loadable/stream_policy.gd")

var active := {}
var linked: Dictionary[String, int] = {}
var chunks: Dictionary[String, EdgarLoadableRenderer2D] = {}
var relics: Dictionary[String, Relic] = {}
var vault: Vault
var sight_mask := 0
var _cells: Dictionary[String, Array] = {}
var _origins := PackedStringArray()
var _hops := -1


func build(model: Vault, renderer: EdgarRenderer2D, streaming: StreamPolicy) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	active.clear()
	linked.clear()
	_hops = -1
	chunks.clear()
	relics.clear()
	vault = model
	_cells.clear()
	for id in vault.centers:
		_cells[id] = [] as Array[Vector2i]
	for cell in vault.floor_map.cells:
		_cells[vault.floor_map.cells[cell]].append(cell)
	for id in vault.centers:
		if not streaming:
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
		if sight_mask:
			_add_trigger(chunk, id)
		streaming.apply(chunk, Vault.TILE)
		chunk.interest_policy = _wants_room.bind(id)
		chunk.content_loaded.connect(_load_room.bind(id))
		chunk.content_unloaded.connect(_unload_room.bind(id))
		add_child(chunk)
		chunks[id] = chunk


func _add_trigger(chunk: EdgarLoadableRenderer2D, id: String) -> void:
	# The room must still detect incoming sight after releasing its artwork.
	var trigger := Area2D.new()
	trigger.monitorable = false
	trigger.collision_layer = 0
	trigger.collision_mask = sight_mask
	var footprint := CollisionPolygon2D.new()
	footprint.polygon = vault.outline(id)
	trigger.add_child(footprint)
	chunk.add_child(trigger)
	chunk.activation_area = trigger


func refresh(observers: Array[Vector2i], hops: int) -> void:
	var points := PackedVector2Array()
	var origins := PackedStringArray()
	for cell in observers:
		points.append(to_global(Vault.pixel(cell)))
		if hops > 0:
			origins.append(vault.floor_map.room_at(cell))
	if hops != _hops or origins != _origins:
		_hops = hops
		_origins = origins
		linked = vault.floor_map.rooms_within_hops(origins, hops)
	for chunk in chunks.values():
		chunk.refresh_for_positions(points)


func _wants_room(_chunk: EdgarLoadableRenderer2D, hits: int, id: String) -> bool:
	return hits != 0 or linked.has(id)


func _load_room(parent: Node, id: String) -> void:
	active[id] = true
	_decorate(parent, id)
	active_changed.emit()


func _unload_room(id: String) -> void:
	active.erase(id)
	relics.erase(id)
	active_changed.emit()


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
