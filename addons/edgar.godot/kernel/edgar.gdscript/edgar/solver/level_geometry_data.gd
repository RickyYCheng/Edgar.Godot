class_name LevelGeometryData
extends RefCounted

var level: LevelDescriptionGrid2D
var graph: UndirectedAdjacencyListGraph
var collapsed: UndirectedAdjacencyListGraph
var instances: Dictionary[RoomTemplateGrid2D, Array] = {}
var shapes: Dictionary[Variant, Array] = {}
var fixed_shapes: Dictionary[Variant, RoomTemplateInstanceGrid2D] = {}
var fixed: Dictionary[Variant, ConfigurationGrid2D] = {}
var operations: Dictionary[Variant, int] = {}
var spaces: ConfigurationSpacesGrid2D
var average_size: int
var error := ""

func _init(description: LevelDescriptionGrid2D) -> void:
	level = description
	error = _prepare()

func _prepare() -> String:
	if not level or level.minimum_room_distance < 0:
		return "Expected a level with nonnegative room distance."
	for mode: int in [level.room_template_repeat_mode_default, level.room_template_repeat_mode_override]:
		if mode < -1 or mode > RoomTemplateRepeatMode.NO_REPEAT:
			return "Invalid room template repeat mode."
	graph = level.get_graph()
	if not graph or not graph.vertices_count:
		return level.error if not graph else "A level needs at least one room."
	collapsed = level.get_graph_without_corridors()
	if not collapsed:
		return level.error
	if not GraphUtils.is_graph_connected(collapsed):
		return "The graph must be connected."
	var factory := ConfigurationSpacesGenerator.new()
	var total := 0
	var count := 0
	var directed := false
	for id: Variant in graph.vertices:
		var choices: Array[RoomTemplateInstanceGrid2D] = []
		for template in level.get_room_description(id).room_templates:
			if not template:
				return "Missing room template for room %s." % [id]
			if not instances.has(template):
				var variants := factory.get_room_template_instances(template)
				if variants.is_empty():
					return factory.error
				instances[template] = variants
				for instance in variants:
					var bounds := instance.room_shape.bounding_rectangle
					total += (bounds.width + bounds.height) / 2
					count += 1
					for door in instance.door_lines:
						if door.type != DoorType.UNDIRECTED:
							directed = true
			choices.append_array(instances[template])
		if choices.is_empty():
			return "A room needs at least one template."
		shapes[id] = choices
	average_size = total / count
	for constraint in level.constraints:
		if not constraint or not graph.has_vertex(constraint.room) or fixed_shapes.has(constraint.room):
			return "Invalid, unknown or duplicate fixed room."
		var id: Variant = constraint.room
		for shape: RoomTemplateInstanceGrid2D in shapes[id]:
			if shape.room_template == constraint.room_template and shape.transformations.has(constraint.transformation):
				fixed_shapes[id] = shape
				operations[id] = constraint.transformation
				break
		if not fixed_shapes.has(id):
			return "Fixed template or transformation unavailable for room %s." % [id]
		shapes[id] = [fixed_shapes[id]] as Array[RoomTemplateInstanceGrid2D]
		if constraint.position != null:
			if not constraint.position is Vector2i:
				return "Fixed positions must be Vector2i."
			var outline := constraint.room_template.outline.transform(constraint.transformation)
			fixed[id] = ConfigurationGrid2D.new(id, fixed_shapes[id], constraint.position + outline.bounding_rectangle.a)
	for id: Variant in fixed_shapes:
		if not collapsed.has_vertex(id) and not graph.get_neighbors(id).all(func(key: Variant) -> bool: return fixed.has(key)):
			return "A constrained corridor needs two fully fixed neighbors."
	spaces = ConfigurationSpacesGrid2D.new(level, shapes, directed)
	if not spaces.error.is_empty():
		return spaces.error
	for edge in graph.edges:
		if not _can_connect(edge):
			return spaces.error if not spaces.error.is_empty() else "No compatible doors for %s -> %s." % [edge.from, edge.to]
	for edge in collapsed.edges:
		if not graph.has_edge(edge.from, edge.to) and not _can_connect(edge):
			return spaces.error if not spaces.error.is_empty() else "No feasible corridor between %s and %s." % [edge.from, edge.to]
	return spaces.error

func _can_connect(edge: EdgarEdge) -> bool:
	for first: RoomTemplateInstanceGrid2D in shapes[edge.from]:
		for second: RoomTemplateInstanceGrid2D in shapes[edge.to]:
			var a := ConfigurationGrid2D.new(edge.from, first)
			var b := ConfigurationGrid2D.new(edge.to, second)
			var space := spaces.get_configuration_space(a, b)
			if not space:
				return false
			if not space.lines.is_empty():
				return true
	return false

func get_chains(settings: GraphBasedGeneratorConfiguration) -> Array[EdgarChain]:
	var result: Array[EdgarChain] = []
	var used: Dictionary = {}
	if settings.chains.is_empty():
		var decomposition := BreadthFirstChainDecomposition.new(settings.chain_decomposition_configuration)
		for component in _walkable_components():
			var basic: Array = []
			var anchors: Array = []
			for id: Variant in component:
				if collapsed.has_vertex(id):
					basic.append(id)
					if fixed.has(id):
						anchors.append(id)
			var subgraph := GraphAlgorithms.get_induced_subgraph(collapsed, basic)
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
		for chain in settings.chains:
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
			result.append(EdgarChain.new(chain.nodes, chain.number, chain.is_from_face))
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
