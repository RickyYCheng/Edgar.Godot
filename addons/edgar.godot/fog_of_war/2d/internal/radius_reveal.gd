# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends EdgarFogReveal2D

var _radius: float
var _sweep_limit: float
var _last_point := Vector2.INF


func _init(radius: float, sweep_limit: float) -> void:
	_radius = radius
	_sweep_limit = sweep_limit


func needs_update(_delta: float) -> bool:
	return transform.origin != _last_point


func paint(brush: EdgarFogBrush) -> void:
	var point := transform.origin
	var sweep := _last_point.is_finite() and _sweep_limit > 0.0 \
			and _last_point.distance_to(point) <= _sweep_limit
	if sweep:
		var state := EdgarFogGrid.State.EXPLORED if dim_explored else EdgarFogGrid.State.VISIBLE
		brush.paint_stroke(_last_point, point, _radius, state)
	if not sweep or dim_explored:
		brush.paint_circle(point, _radius)
	_last_point = point
