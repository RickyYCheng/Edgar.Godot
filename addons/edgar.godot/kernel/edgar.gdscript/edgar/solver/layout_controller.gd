class_name EdgarLayoutController
extends RefCounted

var error := ""
var trials := 0
var _data: LevelGeometryData
var _settings: GraphBasedGeneratorConfiguration
var _rng: RandomNumberGenerator

func _init(data: LevelGeometryData, settings: GraphBasedGeneratorConfiguration, rng: RandomNumberGenerator) -> void:
	_data = data
	_settings = settings
	_rng = rng
	data.spaces.inject_random_generator(rng)

func get_possible_shapes(layout: Dictionary, id: Variant, relax: bool) -> Array[RoomTemplateInstanceGrid2D]:
	if _data.fixed_shapes.has(id) or not _data.collapsed.has_vertex(id):
		return _data.shapes[id].duplicate()
	var mode := _data.level.room_template_repeat_mode_override
	var choices: Array[RoomTemplateInstanceGrid2D] = []
	while true:
		var excluded: Dictionary = {}
		for placed: ConfigurationGrid2D in layout.values():
			if is_same(placed.room, id):
				continue
			var template := placed.room_shape.room_template
			var rule := mode if mode >= 0 else template.repeat_mode
			if rule < 0:
				rule = _data.level.room_template_repeat_mode_default
			if rule == RoomTemplateRepeatMode.NO_REPEAT or (rule == RoomTemplateRepeatMode.NO_IMMEDIATE and _data.collapsed.has_edge(id, placed.room)):
				excluded[template] = true
		for shape: RoomTemplateInstanceGrid2D in _data.shapes[id]:
			if not excluded.has(shape.room_template):
				choices.append(shape)
		if not choices.is_empty() or not relax or mode == RoomTemplateRepeatMode.ALLOW_REPEAT:
			break
		mode = RoomTemplateRepeatMode.ALLOW_REPEAT if mode == RoomTemplateRepeatMode.NO_IMMEDIATE else RoomTemplateRepeatMode.NO_IMMEDIATE
	return choices

func _neighbors(layout: Dictionary, id: Variant, corridor: bool) -> Array[ConfigurationGrid2D]:
	var graph := _data.graph if corridor else _data.collapsed
	var result: Array[ConfigurationGrid2D] = []
	for neighbor: Variant in graph.get_neighbors(id):
		if layout.has(neighbor):
			result.append(layout[neighbor])
	return result

func add_chain(layout: Dictionary, chain: EdgarChain, corridors: bool) -> bool:
	trials = 0
	# Only the base controller can substitute bounded scoring for node_energy().
	var use_bounds: bool = get_script() == EdgarLayoutController
	for id: Variant in chain.nodes:
		if _data.collapsed.has_vertex(id) == corridors or layout.has(id):
			continue
		var neighbors := _neighbors(layout, id, corridors)
		if corridors and neighbors.size() != 2:
			return false
		var shapes := get_possible_shapes(layout, id, not _settings.throw_if_repeat_mode_not_satisfied)
		if shapes.is_empty():
			error = "Cannot satisfy template repeat mode for room %s." % [id]
			return false
		EdgarRandom.shuffle(shapes, _rng)
		if neighbors.is_empty():
			var template := shapes[0].room_template
			if not _data.fixed_shapes.has(id):
				var options := _data.level.get_room_description(id).room_templates
				template = options[_rng.randi_range(0, options.size() - 1)]
			for shape in shapes:
				if shape.room_template == template:
					layout[id] = ConfigurationGrid2D.new(id, shape)
					break
			trials += 1
			continue
		var best: ConfigurationGrid2D
		var best_energy := INF
		var placed: Array
		var bounds: Array[Rect2i]
		if use_bounds:
			placed = layout.values()
			bounds = _placement_bounds(id, placed)
		for shape in shapes:
			var candidate := ConfigurationGrid2D.new(id, shape)
			var space := _data.spaces.get_maximum_intersection(candidate, neighbors)
			if not space or (corridors and space.configurations_satisfied != 2):
				continue
			for position in space.shuffle_and_sample_positions(20, _rng):
				trials += 1
				candidate.position = position
				# A full intersection already certifies both corridor doors.
				var certified := corridors and _settings.optimize_corridor_constraints
				var energy := (_sample_energy(placed, bounds, candidate, certified)
					if use_bounds else node_energy(layout, candidate, certified))
				if energy < best_energy:
					best_energy = energy
					best = ConfigurationGrid2D.new(id, shape, position)
				if best_energy == 0:
					break
			if best_energy == 0:
				break
		if corridors and best_energy != 0:
			return false
		layout[id] = best if best else ConfigurationGrid2D.new(id, shapes[0])
	return true

## Keep enough signed range for differences of two world coordinates and
## Rect2i.grow(). An empty box requests the original pair calculation.
func _world_bounds(config: ConfigurationGrid2D, margin: int) -> Rect2i:
	const LIMIT := 1 << 29
	var box := config.room_shape.room_shape.bounding_rectangle
	var pos := config.position
	if margin >= LIMIT or absi(pos.x) >= LIMIT or absi(pos.y) >= LIMIT:
		return Rect2i()
	if box.a != Vector2i.ZERO or box.b.x >= LIMIT or box.b.y >= LIMIT:
		return Rect2i()
	return Rect2i(pos, box.b).grow(margin)

## All samples for this room see the same placed configurations in the same
## order. Direct and corridor connections need door checks even at a distance.
func _placement_bounds(id: Variant, placed: Array) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for other: ConfigurationGrid2D in placed:
		if _data.graph.has_edge(id, other.room) or _data.collapsed.has_edge(id, other.room):
			result.append(Rect2i())
		else:
			result.append(_world_bounds(other, 0))
	return result

func _sample_energy(placed: Array, bounds: Array[Rect2i], candidate: ConfigurationGrid2D, certified: bool) -> float:
	var region := _world_bounds(candidate, _data.level.minimum_room_distance)
	var data := EnergyData.new()
	for i in placed.size():
		# Disjoint expanded bounds prove zero overlap and sufficient gap
		# for every rectangle pair, including at the exact minimum distance.
		if region.has_area() and bounds[i].has_area() and not region.intersects(bounds[i]):
			continue
		_accumulate(data, candidate, placed[i], 1, certified)
	return data.get_energy(10.0 * _data.average_size)

func _accumulate(data: EnergyData, a: ConfigurationGrid2D, b: ConfigurationGrid2D,
		weight: int, certified: bool = false) -> void:
	var minimum := _data.level.minimum_room_distance
	var shape := a.room_shape.room_shape
	var other := b.room_shape.room_shape
	var area := PolygonOverlap.overlap_area(shape, a.position, other, b.position)
	data.overlap += area * weight
	if _data.graph.has_edge(a.room, b.room):
		if not certified and area == 0 and not _data.spaces.have_valid_position(a, b):
			data.move_distance += weight * maxi(1, TransformationGrid2D.manhattan_distance(a.center, b.center))
	elif _data.collapsed.has_vertex(a.room) and _data.collapsed.has_vertex(b.room):
		if _data.collapsed.has_edge(a.room, b.room) and not _data.spaces.have_valid_position(a, b):
			data.corridor_distance += weight * maxi(1, TransformationGrid2D.manhattan_distance(a.center, b.center))
		if minimum > 0 and not PolygonOverlap.do_have_minimum_distance(shape, a.position, other, b.position, minimum):
			data.wrong_distance_count += weight

func _components(layout: Dictionary, a: ConfigurationGrid2D, certified: bool = false) -> EnergyData:
	var result := EnergyData.new()
	for b: ConfigurationGrid2D in layout.values():
		if not is_same(a.room, b.room):
			_accumulate(result, a, b, 1, certified)
	return result

func node_energy(layout: Dictionary, a: ConfigurationGrid2D, certified: bool = false) -> float:
	return _components(layout, a, certified).get_energy(10.0 * _data.average_size)

func get_energy(layout: Dictionary, components: Dictionary[Variant, EnergyData] = {}) -> float:
	var energy := 0.0
	for configuration: ConfigurationGrid2D in layout.values():
		var data := _components(layout, configuration)
		components[configuration.room] = data
		energy += data.get_energy(10.0 * _data.average_size)
	return energy

## Configurations are immutable once inserted. A perturbation replaces at most
## one entry, so only ordered pairs incident to that entry need recomputing.
func update_energy(before: Dictionary, after: Dictionary, components: Dictionary[Variant, EnergyData], previous: float) -> float:
	var changed: Variant
	for id: Variant in after:
		if before[id] != after[id]:
			changed = id
			break
	if changed == null:
		return previous
	var energy := 0.0
	for a: ConfigurationGrid2D in after.values():
		var data: EnergyData
		if is_same(a.room, changed):
			data = _components(after, a)
		else:
			data = components[a.room].smart_clone()
			_accumulate(data, a, before[changed], -1)
			_accumulate(data, a, after[changed], 1)
		components[a.room] = data
		energy += data.get_energy(10.0 * _data.average_size)
	return energy

func perturb(layout: Dictionary, chain: EdgarChain) -> void:
	var change_shape := _rng.randf() < 0.4
	var choices: Array = []
	for id: Variant in chain.nodes:
		if not _data.collapsed.has_vertex(id) or _data.fixed.has(id):
			continue
		if change_shape and (_data.fixed_shapes.has(id) or _data.shapes[id].size() <= 2):
			continue
		choices.append(id)
	if choices.is_empty():
		return
	var id: Variant = choices[_rng.randi_range(0, choices.size() - 1)]
	var current: ConfigurationGrid2D = layout[id]
	if not change_shape:
		var space := _data.spaces.get_maximum_intersection(current, _neighbors(layout, id, false))
		if space:
			layout[id] = ConfigurationGrid2D.new(id, current.room_shape, space.get_random_position(_rng))
			return
	if _data.fixed_shapes.has(id) or _data.shapes[id].size() <= 2:
		return
	var shapes := get_possible_shapes(layout, id, false)
	if not shapes.is_empty():
		layout[id] = ConfigurationGrid2D.new(id, shapes[_rng.randi_range(0, shapes.size() - 1)], current.position)

func are_different_enough(first: Dictionary, second: Dictionary) -> bool:
	var difference := 0.0
	for a: ConfigurationGrid2D in first.values():
		if second.has(a.room):
			var b: ConfigurationGrid2D = second[a.room]
			var distance := TransformationGrid2D.manhattan_distance(a.center, b.center)
			difference += pow(5.0 * distance / _data.average_size, 2) * (1 if a.room_shape == b.room_shape else 4)
	return 0.4 * difference >= _data.graph.vertices_count
