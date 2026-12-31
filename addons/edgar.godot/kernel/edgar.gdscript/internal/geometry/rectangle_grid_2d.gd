extends RefCounted

const _RectangleGrid2D := preload("rectangle_grid_2d.gd")
const _TransformationGrid2D := preload("transformation_grid_2d.gd")

var a: Vector2i
var b: Vector2i
var center: Vector2i:
	get: return (a + b) / 2
var area: int:
	get: return width * height
var width: int:
	get: return b.x - a.x
var height: int:
	get: return b.y - a.y

func _init(first: Vector2i, second: Vector2i) -> void:
	a = first.min(second)
	b = first.max(second)

func rotate(degrees: int) -> _RectangleGrid2D:
	if degrees % 90:
		return null
	return _RectangleGrid2D.new(_TransformationGrid2D.rotate(a, degrees), _TransformationGrid2D.rotate(b, degrees))

func translated(offset: Vector2i) -> _RectangleGrid2D:
	return _RectangleGrid2D.new(a + offset, b + offset)
