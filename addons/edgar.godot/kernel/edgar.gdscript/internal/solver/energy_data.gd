extends RefCounted

const _EnergyData := preload("energy_data.gd")

## Keep the sums as 64-bit integers: overlapping area can exceed a Vector4i
## component even when each coordinate is well within Vector2i range.
var overlap := 0
var move_distance := 0
var corridor_distance := 0
var wrong_distance_count := 0
var is_valid: bool:
	get: return overlap == 0 and move_distance == 0 and corridor_distance == 0 and wrong_distance_count == 0

func get_energy(sigma: float) -> float:
	return (exp(overlap / (sigma * 625.0) + move_distance / (sigma * 50.0)) - 1.0) \
		+ (exp(corridor_distance / (sigma * 50.0)) - 1.0) + wrong_distance_count

func smart_clone() -> _EnergyData:
	var copy := _EnergyData.new()
	copy.overlap = overlap
	copy.move_distance = move_distance
	copy.corridor_distance = corridor_distance
	copy.wrong_distance_count = wrong_distance_count
	return copy
