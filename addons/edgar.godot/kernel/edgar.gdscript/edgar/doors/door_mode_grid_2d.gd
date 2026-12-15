@abstract
class_name DoorModeGrid2D
extends RefCounted

var error := ""

@abstract func get_doors(room_shape: PolygonGrid2D) -> Array[DoorLineGrid2D]
