# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The simulation owns exploration. The world, map and network can all
## consume the same field without depending on another view being present.

const Vault := preload("vault.gd")
const Plan := preload("plan.gd")

@export_range(0, 256, 1, "or_greater") var vision_radius := 8:
	set(value):
		value = maxi(value, 0)
		if vision_radius == value:
			return
		vision_radius = value
		if _vault and not _observers.is_empty():
			_reveal()
@export var world_view: EdgarFogOfWar2D
@export var minimap: Plan

var field: EdgarFogGrid
var origin := Vector2i.ZERO
var has_brush: bool:
	get: return is_instance_valid(world_view) and _brush != null and _brush != EdgarFogOfWar2D.DEFAULT_SHADER

var _vault: Vault
var _observers: Array[Vector2i] = []
var _brush: Shader


func _ready() -> void:
	if is_instance_valid(world_view) and world_view.material is ShaderMaterial:
		_brush = world_view.material.shader


func build(vault: Vault) -> void:
	_vault = vault
	_observers.clear()
	# Include chains and hanging decorations outside the floor.
	var bounds := vault.floor_map.bounds.grow(5)
	origin = bounds.position
	field = EdgarFogGrid.new(bounds.size)
	if is_instance_valid(world_view):
		world_view.position = Vector2(origin * Vault.TILE)
		world_view.field = field
	if is_instance_valid(minimap) and minimap.fogged:
		minimap.bind_sight(field, origin)


func observe(cells: Array[Vector2i]) -> void:
	_observers = cells.duplicate()
	_reveal()


func _reveal() -> void:
	_vault.update_sight(field, _observers, origin, vision_radius)


func state_at(cell: Vector2i) -> EdgarFogGrid.State:
	return field.state_at(cell - origin)


func toggle_brush() -> void:
	if has_brush and world_view.material is ShaderMaterial:
		var material: ShaderMaterial = world_view.material
		material.shader = EdgarFogOfWar2D.DEFAULT_SHADER if material.shader == _brush else _brush
