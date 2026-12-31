extends RefCounted

const _BreadthFirstChainDecomposition := preload("breadth_first_chain_decomposition.gd")
const _ConfigurationGrid2D := preload("configuration_grid_2d.gd")
const _ConfigurationSpacesGenerator := preload("../spaces/configuration_spaces_generator.gd")
const _ConfigurationSpacesGrid2D := preload("../spaces/configuration_spaces_grid_2d.gd")
const _DoorType := preload("../doors/door_type.gd")
const _EdgarChain := preload("chain.gd")
const _GraphAlgorithms := preload("../graphs/graph_algorithms.gd")
const _GraphBasedGeneratorConfig := preload("graph_based_generator_config.gd")
const _GraphUtils := preload("../graphs/graph_utils.gd")
const _LevelDescriptionGrid2D := preload("../grid/level_description_grid_2d.gd")
const _RoomTemplateGrid2D := preload("../grid/room_template_grid_2d.gd")
const _RoomTemplateInstanceGrid2D := preload("../spaces/room_template_instance_grid_2d.gd")
const _RoomTemplateRepeatMode := preload("../grid/room_template_repeat_mode.gd")
const _UndirectedAdjacencyListGraph := preload("../graphs/undirected_adjacency_list_graph.gd")

var level: _LevelDescriptionGrid2D
var graph: _UndirectedAdjacencyListGraph
var collapsed: _UndirectedAdjacencyListGraph
var instances: Dictionary[_RoomTemplateGrid2D, Array] = {}
var shapes: Dictionary[Variant, Array] = {}
var fixed_shapes: Dictionary[Variant, _RoomTemplateInstanceGrid2D] = {}
var fixed: Dictionary[Variant, _ConfigurationGrid2D] = {}
var operations: Dictionary[Variant, int] = {}
var spaces: _ConfigurationSpacesGrid2D
var average_size: int
var error := ""
var no_solution := false

# Preparation runs in deterministic units just like the search. Each unit
# transforms one template or tests one pair of shapes on one graph edge.
var _templates: Array[_RoomTemplateGrid2D] = []
var _cursor := 0
var _pair := 0
var _total_size := 0
var _count := 0
var _directed := false
var _factory := _ConfigurationSpacesGenerator.new()

func _init(description: _LevelDescriptionGrid2D, deferred := false) -> void:
	level = description
	error = _validate()
	if not deferred:
		while not prepare_next():
			pass

func _validate() -> String:
	if not level or level.minimum_room_distance < 0:
		return "Expected a level with nonnegative room distance."
	for mode: int in [level.room_template_repeat_mode_default, level.room_template_repeat_mode_override]:
		if mode < -1 or mode > _RoomTemplateRepeatMode.NO_REPEAT:
			return "Invalid room template repeat mode."
	graph = level.get_graph()
	if not graph or not graph.vertices_count:
		return level.error if not graph else "A level needs at least one room."
	collapsed = level.get_graph_without_corridors()
	if not collapsed:
		return level.error
	if not _GraphUtils.is_graph_connected(collapsed):
		return "The graph must be connected."
	var seen := {}
	for id: Variant in graph.vertices:
		var templates := level.get_room_description(id).room_templates
		if templates.is_empty():
			return "A room needs at least one template."
		for template in templates:
			if not template:
				return "Missing room template for room %s." % [id]
			if not seen.has(template):
				seen[template] = true
				_templates.append(template)
	return ""

func prepare_next() -> bool:
	if not error.is_empty():
		return true
	if not spaces:
		if _cursor < _templates.size():
			var template := _templates[_cursor]
			_cursor += 1
			var variants := _factory.get_room_template_instances(template)
			if variants.is_empty():
				error = _factory.error
				return true
			instances[template] = variants
			for instance in variants:
				var bounds := instance.room_shape.bounding_rectangle
				_total_size += (bounds.width + bounds.height) / 2
				_count += 1
				for door in instance.door_lines:
					if door.type != _DoorType.UNDIRECTED:
						_directed = true
			return false
		_templates.clear()
		_factory = null
		_cursor = 0
		error = _configure()
		return not error.is_empty()

	var direct := _cursor < graph.edges.size()
	if not direct and _cursor >= graph.edges.size() + collapsed.edges.size():
		return true
	var edge := graph.edges[_cursor] if direct else collapsed.edges[_cursor - graph.edges.size()]
	if not direct and graph.has_edge(edge.from, edge.to):
		_cursor += 1
		return false
	var first := shapes[edge.from]
	var second := shapes[edge.to]
	var a := _ConfigurationGrid2D.new(edge.from, first[_pair / second.size()])
	var b := _ConfigurationGrid2D.new(edge.to, second[_pair % second.size()])
	var space := spaces.get_configuration_space(a, b)
	if not space:
		error = spaces.error
		return true
	if not space.lines.is_empty():
		_cursor += 1
		_pair = 0
		return false
	_pair += 1
	if _pair < first.size() * second.size():
		return false
	no_solution = true
	var message := "No compatible doors for %s -> %s." if direct else "No feasible corridor between %s and %s."
	error = message % [edge.from, edge.to]
	return true

func _configure() -> String:
	average_size = _total_size / _count
	for id: Variant in graph.vertices:
		var choices: Array[_RoomTemplateInstanceGrid2D] = []
		for template in level.get_room_description(id).room_templates:
			choices.append_array(instances[template])
		shapes[id] = choices
	for constraint in level.constraints:
		if not constraint or not graph.has_vertex(constraint.room) or fixed_shapes.has(constraint.room):
			return "Invalid, unknown or duplicate fixed room."
		var id: Variant = constraint.room
		for shape: _RoomTemplateInstanceGrid2D in shapes[id]:
			if shape.room_template == constraint.room_template and shape.transformations.has(constraint.transformation):
				fixed_shapes[id] = shape
				operations[id] = constraint.transformation
				break
		if not fixed_shapes.has(id):
			return "Fixed template or transformation unavailable for room %s." % [id]
		shapes[id] = [fixed_shapes[id]] as Array[_RoomTemplateInstanceGrid2D]
		if constraint.position != null:
			if not constraint.position is Vector2i:
				return "Fixed positions must be Vector2i."
			var outline := constraint.room_template.outline.transform(constraint.transformation)
			fixed[id] = _ConfigurationGrid2D.new(id, fixed_shapes[id], constraint.position + outline.bounding_rectangle.a)
	for id: Variant in fixed_shapes:
		if not collapsed.has_vertex(id) and not graph.get_neighbors(id).all(func(key: Variant) -> bool: return fixed.has(key)):
			return "A constrained corridor needs two fully fixed neighbors."
	spaces = _ConfigurationSpacesGrid2D.new(level, shapes, _directed)
	return spaces.error

func get_chains(config: _GraphBasedGeneratorConfig) -> Array[_EdgarChain]:
	var result: Array[_EdgarChain] = []
	var used: Dictionary = {}
	if config.chains.is_empty():
		var decomposition := _BreadthFirstChainDecomposition.new(config.chain_decomposition_config)
		for component in _walkable_components():
			var basic: Array = []
			var anchors: Array = []
			for id: Variant in component:
				if collapsed.has_vertex(id):
					basic.append(id)
					if fixed.has(id):
						anchors.append(id)
			var subgraph := _GraphAlgorithms.get_induced_subgraph(collapsed, basic)
			var chains := decomposition.get_chains(subgraph, anchors)
			if chains.is_empty():
				error = decomposition.error
				return []
			for chain in chains:
				chain.number = result.size()
				result.append(chain)
		for id: Variant in fixed:
			used[id] = true
		for chain in result:
			for id: Variant in chain.nodes:
				used[id] = true
			for id: Variant in graph.vertices:
				if not used.has(id) and not collapsed.has_vertex(id) and graph.get_neighbors(id).all(func(key: Variant) -> bool: return used.has(key)):
					chain.nodes.append(id)
					used[id] = true
	else:
		for chain in config.chains:
			if not chain or chain.nodes.is_empty():
				error = "Invalid empty chain."
				return []
			for id: Variant in chain.nodes:
				if used.has(id) or not graph.has_vertex(id):
					error = "Unknown or repeated room in chain."
					return []
				used[id] = true
			for id: Variant in chain.nodes:
				if not collapsed.has_vertex(id):
					for end: Variant in graph.get_neighbors(id):
						if not used.has(end) and not fixed.has(end):
							error = "Corridor occurs before one of its neighbors."
							return []
			result.append(_EdgarChain.new(chain.nodes, chain.number, chain.is_from_face))
		for id: Variant in graph.vertices:
			if not used.has(id) and not fixed.has(id):
				error = "Chain list omits an unfixed room."
				return []
	return result

## Interior fixed rooms are already placed. Keep the fixed border so each
## remaining component can grow from its own anchors.
func _walkable_components() -> Array[Array]:
	var vertices := graph.vertices
	if fixed.is_empty():
		return [vertices]
	var remaining: Dictionary = {}
	for id: Variant in vertices:
		if not fixed.has(id) or graph.get_neighbors(id).any(func(n: Variant) -> bool: return not fixed.has(n)):
			remaining[id] = true
	var components: Array[Array] = []
	while not remaining.is_empty():
		var queue := [remaining.keys()[0]]
		remaining.erase(queue[0])
		var index := 0
		while index < queue.size():
			for neighbor: Variant in graph.get_neighbors(queue[index]):
				if remaining.erase(neighbor):
					queue.append(neighbor)
			index += 1
		components.append(queue)
	return components
