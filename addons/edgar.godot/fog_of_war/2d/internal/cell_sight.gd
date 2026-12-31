# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends EdgarFogReveal2D

var _radius: int
var _interval: float
var _last_cell := Vector2i.MAX
var _with_walls := false
var _samples: Dictionary[Vector2i, bool] = {}
var _elapsed := 0.0


func _init(radius: int, interval: float) -> void:
	_radius = radius
	_interval = interval


func needs_update(delta: float) -> bool:
	if cell != _last_cell or _with_walls != blocker_query.is_valid():
		return true
	# TileMapLayer.changed does not cover individual runtime cell edits.
	if not _with_walls or _interval <= 0:
		return false
	_elapsed += delta
	if _elapsed < _interval:
		return false
	_elapsed = 0.0
	for sample in _samples:
		if _samples[sample] != blocker_query.call(sample):
			return true
	return false


func paint(brush: EdgarFogBrush) -> void:
	_last_cell = cell
	_elapsed = 0.0
	_samples.clear()
	_with_walls = blocker_query.is_valid()
	if _with_walls:
		brush.field.reveal_sight(cell, _radius, _sample_wall)
	else:
		brush.field.paint_circle(cell, _radius)


func _sample_wall(coord: Vector2i) -> bool:
	if not _samples.has(coord):
		_samples[coord] = blocker_query.call(coord)
	return _samples[coord]
