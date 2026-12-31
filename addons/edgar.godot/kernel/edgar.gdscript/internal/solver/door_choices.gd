extends RefCounted

const _ConfigurationGrid2D := preload("configuration_grid_2d.gd")
const _ConfigurationSpacesGrid2D := preload("../spaces/configuration_spaces_grid_2d.gd")
const _DoorLineGrid2D := preload("../doors/door_line_grid_2d.gd")

## A range of valid starts in the first room's coordinates. For a corridor,
## the first room is always the corridor, even on an incoming graph edge.
class _Choice:
	var entry: _DoorLineGrid2D
	var exit: _DoorLineGrid2D
	var low: int
	var high: int

	func _init(a: _DoorLineGrid2D, b: _DoorLineGrid2D, start: int, end: int) -> void:
		entry = a
		exit = b
		low = start
		high = end

static func available(spaces: _ConfigurationSpacesGrid2D, a: _ConfigurationGrid2D, b: _ConfigurationGrid2D,
		reverse: bool = false) -> Array[_Choice]:
	# Preserve source order on a reversed edge so seeded draws stay reproducible.
	var space := spaces.get_configuration_space(a, b) if reverse else spaces.get_configuration_space(b, a)
	var delta := a.position - b.position if reverse else b.position - a.position
	var result: Array[_Choice] = []
	if not space or not space.contains(delta):
		return result
	for source in space.reverse_doors:
		var index := source.configuration_space_line.contains(delta)
		if index < 0:
			continue
		var entry := source.other_door_line if reverse else source.door_line
		var exit := source.door_line if reverse else source.other_door_line
		result.append(_Choice.new(entry, exit, maxi(0, index - exit.line.length), mini(index, entry.line.length)))
	return result

## Keep only starts that leave a distinct door for the opposite end. Two
## zero-length doors on adjacent walls may still coincide at a corner.
static func with_exit(entries: Array[_Choice], exits: Array[_Choice]) -> Array[_Choice]:
	var result: Array[_Choice] = []
	for a in entries:
		var all_valid := false
		var blocked: Variant = null
		for b in exits:
			if a.entry.equals(b.entry):
				continue
			if a.entry.length or b.entry.length or b.low != b.high:
				all_valid = true
				break
			var point := b.entry.line.get_nth_point(b.low)
			if blocked != null and blocked != point:
				all_valid = true
				break
			blocked = point
		if all_valid:
			result.append(a)
		elif blocked != null:
			var cut := a.entry.line.contains(blocked)
			if cut < a.low or cut > a.high:
				result.append(a)
			else:
				if cut > a.low:
					result.append(_Choice.new(a.entry, a.exit, a.low, cut - 1))
				if cut < a.high:
					result.append(_Choice.new(a.entry, a.exit, cut + 1, a.high))
	return result

static func can_open(spaces: _ConfigurationSpacesGrid2D, corridor: _ConfigurationGrid2D,
		first: _ConfigurationGrid2D, second: _ConfigurationGrid2D) -> bool:
	return not with_exit(available(spaces, corridor, first), available(spaces, corridor, second)).is_empty()

static func choose(choices: Array[_Choice], rng: RandomNumberGenerator, reverse: bool) -> _Choice:
	var total := 0
	var selected: _Choice
	for choice in choices:
		total += choice.high - choice.low + 1
		var index := rng.randi_range(0, total - 1)
		if index <= choice.high - choice.low:
			var start := choice.high - index if reverse else choice.low + index
			selected = _Choice.new(choice.entry, choice.exit, start, start)
	return selected
