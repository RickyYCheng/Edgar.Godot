class_name PolygonGrid2DBuilder
extends RefCounted

var _points: Array[Vector2i] = []

func add_point(x: int, y: int) -> PolygonGrid2DBuilder:
	_points.append(Vector2i(x, y))
	return self

func build() -> PolygonGrid2D:
	var polygon := PolygonGrid2D.new(_points)
	return polygon if polygon.error.is_empty() else null
