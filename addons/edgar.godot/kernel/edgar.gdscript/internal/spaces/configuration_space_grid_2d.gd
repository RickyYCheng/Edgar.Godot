extends RefCounted

const _ConfigurationSpaceSourceGrid2D := preload("configuration_space_source_grid_2d.gd")
const _EdgarRandom := preload("../solver/edgar_random.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

var lines: Array[_OrthogonalLineGrid2D]
var reverse_doors: Array[_ConfigurationSpaceSourceGrid2D]
var configurations_satisfied: int

func _init(segments: Array[_OrthogonalLineGrid2D] = [], sources: Array[_ConfigurationSpaceSourceGrid2D] = [], satisfied: int = 0) -> void:
	lines = segments
	reverse_doors = sources
	configurations_satisfied = satisfied

func contains(point: Vector2i) -> bool:
	for line in lines:
		if line.contains(point) >= 0:
			return true
	return false

func get_random_position(rng: RandomNumberGenerator) -> Vector2i:
	var total := 0
	for line in lines:
		total += line.length + 1
	# Preserve the original draw whenever the inclusive bound fits randi_range().
	var index := rng.randi_range(0, total - 1) if total <= 1 << 31 else _wide_index(rng, total)
	for line in lines:
		if index <= line.length:
			return line.get_nth_point(index)
		index -= line.length + 1
	assert(false, "Cannot sample an empty space.")
	return Vector2i.ZERO

static func _wide_index(rng: RandomNumberGenerator, total: int) -> int:
	# Draw uniformly from whole 32-bit blocks and reject the unused tail.
	var last_block := (total - 1) >> 32
	var index := total
	while index >= total:
		index = rng.randi()
		if last_block > 0:
			index |= rng.randi_range(0, last_block) << 32
	return index

func shuffle_and_sample_positions(max_points_per_line: int, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if max_points_per_line <= 0:
		return result
	var order := lines.duplicate()
	_EdgarRandom.shuffle(order, rng)
	for line: _OrthogonalLineGrid2D in order:
		if line.length > max_points_per_line:
			var step := line.length / max_points_per_line
			for i in max_points_per_line - 1:
				result.append(line.get_nth_point(i * step))
			result.append(line.to)
		else:
			var points := line.get_points()
			_EdgarRandom.shuffle(points, rng)
			result.append_array(points)
	return result
