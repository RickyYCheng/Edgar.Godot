extends RefCounted

const _ConfigurationGrid2D := preload("../solver/configuration_grid_2d.gd")
const _ConfigurationSpaceDirection := preload("configuration_space_direction.gd")
const _ConfigurationSpaceGrid2D := preload("configuration_space_grid_2d.gd")
const _ConfigurationSpaceSourceGrid2D := preload("configuration_space_source_grid_2d.gd")
const _ConfigurationSpacesGenerator := preload("configuration_spaces_generator.gd")
const _ConfigurationSpacesGrid2D := preload("configuration_spaces_grid_2d.gd")
const _EdgarRandom := preload("../solver/edgar_random.gd")
const _LevelDescriptionGrid2D := preload("../grid/level_description_grid_2d.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")
const _OrthogonalLineIntersection := preload("../geometry/orthogonal_line_intersection.gd")
const _RoomTemplateInstanceGrid2D := preload("room_template_instance_grid_2d.gd")
const _UndirectedAdjacencyListGraph := preload("../graphs/undirected_adjacency_list_graph.gd")

# The level owns its template instances. Reuse their clipped corridor legs
# across different pairs of end rooms, preserving source order and direction.
class _LevelGenerator extends _ConfigurationSpacesGenerator:
	var _legs: Dictionary[Array, Array] = {}

	func _placements(moving: _RoomTemplateInstanceGrid2D, fixed: _RoomTemplateInstanceGrid2D,
			direction: int) -> Array[_ConfigurationSpaceSourceGrid2D]:
		var key := [moving, fixed, direction]
		if _legs.has(key):
			return _legs[key]
		var placements := super(moving, fixed, direction)
		if error.is_empty():
			_legs[key] = placements
		return placements

var error := ""
var generator: _ConfigurationSpacesGenerator = _LevelGenerator.new()
var _rng := RandomNumberGenerator.new()
var _direct: Dictionary[Array, _ConfigurationSpaceGrid2D] = {}
var _over_corridors: Dictionary[Array, _ConfigurationSpaceGrid2D] = {}
var _corridors: Dictionary[Array, Variant] = {}
var _graph: _UndirectedAdjacencyListGraph
var _collapsed: _UndirectedAdjacencyListGraph
var _shapes: Dictionary[Variant, Array]

func _init(level: _LevelDescriptionGrid2D, shapes: Dictionary[Variant, Array], directed: bool) -> void:
	_shapes = shapes
	_graph = level.get_graph(false, directed)
	_collapsed = level.get_graph(true, directed)
	if not _graph or not _collapsed:
		error = level.error
		return
	for room: Variant in _graph.vertices:
		if level.get_room_description(room).is_corridor:
			var ends := _graph.get_neighbors(room)
			_corridors[ends] = room
			_corridors[[ends[1], ends[0]]] = room

func inject_random_generator(rng: RandomNumberGenerator) -> void:
	_rng = rng

func get_configuration_space(a: _ConfigurationGrid2D, b: _ConfigurationGrid2D) -> _ConfigurationSpaceGrid2D:
	var corridor: Variant = _corridors.get([a.room, b.room])
	var graph := _graph if corridor == null else _collapsed
	var direction := _ConfigurationSpaceDirection.FROM_FIXED_TO_MOVING
	if graph.is_directed and graph.has_edge(a.room, b.room):
		direction = _ConfigurationSpaceDirection.FROM_MOVING_TO_FIXED
	# Different corridor IDs with identical template instances have the same sweep.
	var cache := _direct if corridor == null else _over_corridors
	var key := [a.room_shape, b.room_shape, direction]
	if corridor != null:
		key.append(_shapes[corridor])
	if not cache.has(key):
		var space: _ConfigurationSpaceGrid2D
		if corridor == null:
			space = generator.get_space(a.room_shape, b.room_shape, direction)
		else:
			space = generator.get_configuration_space_over_corridors(a.room_shape, b.room_shape, _shapes[corridor], direction)
		if not space:
			error = generator.error
			return null
		cache[key] = space
	return cache[key]

func have_valid_position(a: _ConfigurationGrid2D, b: _ConfigurationGrid2D) -> bool:
	var space := get_configuration_space(a, b)
	return space != null and space.contains(a.position - b.position)

# Only direct room-to-door spaces are used to reconstruct a finished map.
func _release_corridors() -> void:
	if generator is _LevelGenerator:
		generator._legs.clear()
	_over_corridors.clear()

func get_maximum_intersection(main: _ConfigurationGrid2D, neighbors: Array[_ConfigurationGrid2D]) -> _ConfigurationSpaceGrid2D:
	var spaces: Array[Array] = []
	for neighbor in neighbors:
		var space := get_configuration_space(main, neighbor)
		if not space:
			return null
		var moved: Array[_OrthogonalLineGrid2D] = []
		for line in space.lines:
			moved.append(line.translated(neighbor.position))
		if not moved.is_empty():
			spaces.append(moved)
	_EdgarRandom.shuffle(spaces, _rng)
	return _intersect(spaces, 0, [], 0, null)

# A custom space provider may have additional position constraints.
func _covers_all_neighbors(space: _ConfigurationSpaceGrid2D, count: int) -> bool:
	return get_script() == _ConfigurationSpacesGrid2D and generator.get_script() == _LevelGenerator \
		and space.configurations_satisfied == count

## Branch and bound over subsets; a tie keeps the first shuffled subset.
func _intersect(spaces: Array[Array], start: int, current: Array[_OrthogonalLineGrid2D],
		count: int, best: _ConfigurationSpaceGrid2D) -> _ConfigurationSpaceGrid2D:
	for i in range(start, spaces.size()):
		if best and count + spaces.size() - i <= best.configurations_satisfied:
			break
		var lines: Array[_OrthogonalLineGrid2D] = spaces[i]
		if count:
			lines = _OrthogonalLineIntersection.get_intersections(current, lines)
		if lines.is_empty():
			continue
		if not best or count + 1 > best.configurations_satisfied:
			best = _ConfigurationSpaceGrid2D.new(lines, [], count + 1)
		best = _intersect(spaces, i + 1, lines, count + 1, best)
	return best
