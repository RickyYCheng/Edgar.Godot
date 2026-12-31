extends RefCounted

const PolygonGrid2D := preload("polygon_grid_2d.gd")
const PolygonGrid2DBuilder := preload("polygon_grid_2d_builder.gd")

var _points: Array[Vector2i] = []

func add_point(x: int, y: int) -> PolygonGrid2DBuilder:
	_points.append(Vector2i(x, y))
	return self

func build() -> PolygonGrid2D:
	var polygon := PolygonGrid2D.new(_points)
	return polygon if polygon.error.is_empty() else null
