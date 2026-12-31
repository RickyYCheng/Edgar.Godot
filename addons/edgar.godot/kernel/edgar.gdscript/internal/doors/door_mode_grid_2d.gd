@abstract
extends RefCounted

const _DoorLineGrid2D := preload("door_line_grid_2d.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")

var error := ""

@abstract func get_doors(room_shape: _PolygonGrid2D) -> Array[_DoorLineGrid2D]
