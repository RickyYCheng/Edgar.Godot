@abstract
extends RefCounted

const DoorLineGrid2D := preload("door_line_grid_2d.gd")
const PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")

var error := ""

@abstract func get_doors(room_shape: PolygonGrid2D) -> Array[DoorLineGrid2D]
