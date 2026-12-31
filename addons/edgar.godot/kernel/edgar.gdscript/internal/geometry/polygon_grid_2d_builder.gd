extends RefCounted

const _PolygonGrid2D := preload("polygon_grid_2d.gd")
const _PolygonGrid2DBuilder := preload("polygon_grid_2d_builder.gd")

var _points: Array[Vector2i] = []

func add_point(x: int, y: int) -> _PolygonGrid2DBuilder:
	_points.append(Vector2i(x, y))
	return self

func build() -> _PolygonGrid2D:
	var polygon := _PolygonGrid2D.new(_points)
	return polygon if polygon.error.is_empty() else null
