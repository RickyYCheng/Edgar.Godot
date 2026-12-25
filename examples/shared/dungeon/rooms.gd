# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D

const Vault := preload("vault.gd")
const Stonework := preload("stonework.gd")
const Relic := preload("../relic.gd")

var relics: Dictionary[String, Relic] = {}
var vault: Vault
var _cells: Dictionary[String, Array] = {}


func build(model: Vault, renderer: EdgarRenderer2D) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	relics.clear()
	vault = model
	_cells.clear()
	for id in vault.centers:
		_cells[id] = [] as Array[Vector2i]
	for cell in vault.floor_map.cells:
		_cells[vault.floor_map.cells[cell]].append(cell)
	for id in vault.centers:
		_make_room(id, renderer)


func _make_room(id: String, _renderer: EdgarRenderer2D) -> void:
	_decorate(self, id)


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
