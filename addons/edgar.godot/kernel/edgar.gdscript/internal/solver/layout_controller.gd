extends RefCounted

const _ConfigurationGrid2D := preload("configuration_grid_2d.gd")
const _EdgarChain := preload("chain.gd")
const _EdgarLayoutController := preload("layout_controller.gd")
const _EdgarRandom := preload("edgar_random.gd")
const _EnergyData := preload("energy_data.gd")
const _GraphBasedGeneratorConfig := preload("graph_based_generator_config.gd")
const _LevelGeometryData := preload("level_geometry_data.gd")
const _PolygonOverlap := preload("../geometry/polygon_overlap.gd")
const _RoomTemplateInstanceGrid2D := preload("../spaces/room_template_instance_grid_2d.gd")
const _RoomTemplateRepeatMode := preload("../grid/room_template_repeat_mode.gd")
const _TransformationGrid2D := preload("../geometry/transformation_grid_2d.gd")

const _Doors := preload("door_choices.gd")

var error := ""
var trials := 0
var _data: _LevelGeometryData
var _config: _GraphBasedGeneratorConfig
var _rng: RandomNumberGenerator

func _init(data: _LevelGeometryData, config: _GraphBasedGeneratorConfig, rng: RandomNumberGenerator) -> void:
	_data = data
	_config = config
	_rng = rng
	data.spaces.inject_random_generator(rng)

func get_possible_shapes(layout: Dictionary, id: Variant, relax: bool) -> Array[_RoomTemplateInstanceGrid2D]:
	if _data.fixed_shapes.has(id) or not _data.collapsed.has_vertex(id):
		return _data.shapes[id].duplicate()
	var mode := _data.level.room_template_repeat_mode_override
	var choices: Array[_RoomTemplateInstanceGrid2D] = []
	while true:
		var excluded: Dictionary = {}
		for placed: _ConfigurationGrid2D in layout.values():
			if is_same(placed.room, id):
				continue
			var template := placed.room_shape.room_template
			var rule := mode if mode >= 0 else template.repeat_mode
			if rule < 0:
				rule = _data.level.room_template_repeat_mode_default
			if rule == _RoomTemplateRepeatMode.NO_REPEAT or (rule == _RoomTemplateRepeatMode.NO_IMMEDIATE and _data.collapsed.has_edge(id, placed.room)):
				excluded[template] = true
		for shape: _RoomTemplateInstanceGrid2D in _data.shapes[id]:
			if not excluded.has(shape.room_template):
				choices.append(shape)
		if not choices.is_empty() or not relax or mode == _RoomTemplateRepeatMode.ALLOW_REPEAT:
			break
		mode = _RoomTemplateRepeatMode.ALLOW_REPEAT if mode == _RoomTemplateRepeatMode.NO_IMMEDIATE else _RoomTemplateRepeatMode.NO_IMMEDIATE
	return choices

func _neighbors(layout: Dictionary, id: Variant, corridor: bool) -> Array[_ConfigurationGrid2D]:
	var graph := _data.graph if corridor else _data.collapsed
	var result: Array[_ConfigurationGrid2D] = []
	for neighbor: Variant in graph.get_neighbors(id):
		if layout.has(neighbor):
			result.append(layout[neighbor])
	return result

func add_chain(layout: Dictionary, chain: _EdgarChain, corridors: bool) -> bool:
	var total := 0
	for id: Variant in chain.nodes:
		if not add_room(layout, id, corridors):
			trials += total
			return false
		total += trials
	trials = total
	return true

# A chain can yield inside a single large shape/position sweep. Keep the
# shuffled candidates so resuming consumes exactly the same random draws.
class _Placement:
	var neighbors: Array[_ConfigurationGrid2D]
	var shapes: Array[_RoomTemplateInstanceGrid2D]
	var positions: Array[Vector2i]
	var best: _ConfigurationGrid2D
	var candidate: _ConfigurationGrid2D
	var best_energy := INF
	var shape_index := 0
	var position_index := 0
	var placed: Array
	var bounds: Array[Rect2i]
	var use_bounds := false
	var satisfied: Array[_ConfigurationGrid2D]
	var trials := 0
	var success := false

func add_room(layout: Dictionary, id: Variant, corridors: bool) -> bool:
	var placement := _Placement.new()
	while not advance_placement(placement, layout, id, corridors):
		pass
	trials = placement.trials
	return placement.success

func advance_placement(p: _Placement, layout: Dictionary, id: Variant, corridor: bool) -> bool:
	if p.shapes.is_empty():
		if _data.collapsed.has_vertex(id) == corridor or layout.has(id):
			p.success = true
			return true
		p.neighbors = _neighbors(layout, id, corridor)
		if corridor and p.neighbors.size() != 2:
			return true
		p.shapes = get_possible_shapes(layout, id, not _config.throw_if_repeat_mode_not_satisfied)
		if p.shapes.is_empty():
			error = "Cannot satisfy template repeat mode for room %s." % [id]
			return true
		_EdgarRandom.shuffle(p.shapes, _rng)
		if p.neighbors.is_empty():
			var template := p.shapes[0].room_template
			if not _data.fixed_shapes.has(id):
				var options := _data.level.get_room_description(id).room_templates
				template = options[_rng.randi_range(0, options.size() - 1)]
			for shape in p.shapes:
				if shape.room_template == template:
					layout[id] = _ConfigurationGrid2D.new(id, shape)
					p.trials = 1
					p.success = true
					break
			return true
		# An override of node_energy() must see every tested candidate.
		p.use_bounds = get_script() == _EdgarLayoutController
		if p.use_bounds:
			p.placed = layout.values()
			p.bounds = _placement_bounds(id, p.placed)
	if p.position_index == p.positions.size():
		if p.shape_index == p.shapes.size():
			if not corridor:
				layout[id] = p.best if p.best else _ConfigurationGrid2D.new(id, p.shapes[0])
				p.success = true
			return true
		p.candidate = _ConfigurationGrid2D.new(id, p.shapes[p.shape_index])
		p.shape_index += 1
		var space := _data.spaces.get_maximum_intersection(p.candidate, p.neighbors)
		if space and (not corridor or space.configurations_satisfied == 2):
			p.satisfied.clear()
			if p.use_bounds and not corridor and _data.spaces._covers_all_neighbors(space, p.neighbors.size()):
				for other in p.neighbors:
					if _world_bounds(other, 0).has_area():
						p.satisfied.append(other)
			p.positions = space.shuffle_and_sample_positions(20, _rng)
			p.position_index = 0
		return false

	var certified := corridor and _config.optimize_corridor_constraints
	for index in range(p.position_index, mini(p.positions.size(), p.position_index + 8)):
		p.trials += 1
		p.position_index += 1
		p.candidate.position = p.positions[index]
		if corridor and not _Doors.can_open(_data.spaces, p.candidate, p.neighbors[0], p.neighbors[1]):
			continue
		var energy := (_sample_energy(p.placed, p.bounds, p.candidate, certified, p.satisfied)
			if p.use_bounds else node_energy(layout, p.candidate, certified))
		if energy == 0:
			layout[id] = p.candidate
			p.success = true
			return true
		if energy < p.best_energy:
			p.best_energy = energy
			p.best = _ConfigurationGrid2D.new(id, p.candidate.room_shape, p.candidate.position)
	return false

## Keep enough signed range for differences of two world coordinates and
## Rect2i.grow(). An empty box requests the original pair calculation.
func _world_bounds(placement: _ConfigurationGrid2D, margin: int) -> Rect2i:
	const LIMIT := 1 << 29
	var box := placement.room_shape.room_shape.bounding_rectangle
	var pos := placement.position
	if margin >= LIMIT or absi(pos.x) >= LIMIT or absi(pos.y) >= LIMIT:
		return Rect2i()
	if box.a != Vector2i.ZERO or box.b.x >= LIMIT or box.b.y >= LIMIT:
		return Rect2i()
	return Rect2i(pos, box.b).grow(margin)

## All samples for this room see the same placed configurations in the same
## order. Direct and corridor connections need door checks even at a distance.
func _placement_bounds(id: Variant, placed: Array) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for other: _ConfigurationGrid2D in placed:
		if _data.graph.has_edge(id, other.room) or _data.collapsed.has_edge(id, other.room):
			result.append(Rect2i())
		else:
			result.append(_world_bounds(other, 0))
	return result

func _sample_energy(placed: Array, bounds: Array[Rect2i], candidate: _ConfigurationGrid2D,
		certified: bool, satisfied: Array[_ConfigurationGrid2D] = []) -> float:
	var minimum := _data.level.minimum_room_distance
	var region := _world_bounds(candidate, minimum)
	var data := _EnergyData.new()
	for i in placed.size():
		# Disjoint expanded bounds prove zero overlap and sufficient gap
		# for every rectangle pair, including at the exact minimum distance.
		if region.has_area() and bounds[i].has_area() and not region.intersects(bounds[i]):
			continue
		var other: _ConfigurationGrid2D = placed[i]
		if region.has_area() and satisfied.has(other):
			# The intersection already excludes overlap and proves door fit.
			# Only the gap across a corridor can still be too small.
			if minimum > 0 and not _data.graph.has_edge(candidate.room, other.room):
				_check_spacing(data, candidate, other, minimum, 1)
		else:
			_accumulate(data, candidate, other, 1, certified)
	return data.get_energy(10.0 * _data.average_size)

func _accumulate(data: _EnergyData, a: _ConfigurationGrid2D, b: _ConfigurationGrid2D,
		weight: int, certified: bool = false) -> void:
	var minimum := _data.level.minimum_room_distance
	var shape := a.room_shape.room_shape
	var other := b.room_shape.room_shape
	var area := _PolygonOverlap.overlap_area(shape, a.position, other, b.position)
	data.overlap += area * weight
	if _data.graph.has_edge(a.room, b.room):
		if not certified and area == 0 and not _data.spaces.have_valid_position(a, b):
			data.move_distance += weight * maxi(1, _TransformationGrid2D.manhattan_distance(a.center, b.center))
	elif _data.collapsed.has_vertex(a.room) and _data.collapsed.has_vertex(b.room):
		if _data.collapsed.has_edge(a.room, b.room) and not _data.spaces.have_valid_position(a, b):
			data.corridor_distance += weight * maxi(1, _TransformationGrid2D.manhattan_distance(a.center, b.center))
		if minimum > 0:
			_check_spacing(data, a, b, minimum, weight)

func _check_spacing(data: _EnergyData, a: _ConfigurationGrid2D, b: _ConfigurationGrid2D, minimum: int, weight: int) -> void:
	if not _PolygonOverlap.do_have_minimum_distance(a.room_shape.room_shape, a.position, b.room_shape.room_shape, b.position, minimum):
		data.wrong_distance_count += weight

func _components(layout: Dictionary, a: _ConfigurationGrid2D, certified: bool = false) -> _EnergyData:
	var result := _EnergyData.new()
	for b: _ConfigurationGrid2D in layout.values():
		if not is_same(a.room, b.room):
			_accumulate(result, a, b, 1, certified)
	return result

func node_energy(layout: Dictionary, a: _ConfigurationGrid2D, certified: bool = false) -> float:
	return _components(layout, a, certified).get_energy(10.0 * _data.average_size)

# Each row contributes a single room's score, in layout order. Yielding between
# rows keeps large fixed layouts and final validation within the same scheduler.
class _EnergyScan:
	var layout: Dictionary
	var rooms: Array
	var bounds: Array[Rect2i]
	var components: Dictionary[Variant, _EnergyData]
	var cursor := 0
	var energy := 0.0

func _start_scan(layout: Dictionary, components: Dictionary[Variant, _EnergyData] = {}) -> _EnergyScan:
	var scan := _EnergyScan.new()
	scan.layout = layout
	scan.rooms = layout.values()
	scan.components = components
	if scan.rooms.size() > 4 and get_script() == _EdgarLayoutController:
		for room: _ConfigurationGrid2D in scan.rooms:
			scan.bounds.append(_world_bounds(room, 0))
	return scan

func _scan_row(scan: _EnergyScan) -> bool:
	if scan.cursor == scan.rooms.size():
		return true
	var a: _ConfigurationGrid2D = scan.rooms[scan.cursor]
	var data: _EnergyData
	if scan.bounds.is_empty():
		data = _components(scan.layout, a)
	else:
		data = _EnergyData.new()
		var region := _world_bounds(a, _data.level.minimum_room_distance)
		var neighbors := _data.graph.get_neighbors(a.room)
		neighbors.append_array(_data.collapsed.get_neighbors(a.room))
		for i in scan.rooms.size():
			if i == scan.cursor:
				continue
			var b: _ConfigurationGrid2D = scan.rooms[i]
			var bounds := scan.bounds[i]
			if region.has_area() and bounds.has_area() and not region.intersects(bounds) and not neighbors.has(b.room):
				continue
			_accumulate(data, a, b, 1)
	scan.components[a.room] = data
	scan.energy += data.get_energy(10.0 * _data.average_size)
	scan.cursor += 1
	return scan.cursor == scan.rooms.size()

func get_energy(layout: Dictionary, components: Dictionary[Variant, _EnergyData] = {}) -> float:
	var scan := _start_scan(layout, components)
	while not _scan_row(scan):
		pass
	return scan.energy

# A move only changes overlap or clearance inside its old and new bounds.
# Connected rooms still need their door constraints checked at any distance.
func _affected_rooms(layout: Dictionary, old: _ConfigurationGrid2D, moved: _ConfigurationGrid2D) -> Dictionary:
	if layout.size() <= 4 or get_script() != _EdgarLayoutController:
		return layout
	var margin := _data.level.minimum_room_distance
	var previous := _world_bounds(old, margin)
	var current := _world_bounds(moved, margin)
	if not previous.has_area() or not current.has_area():
		return layout
	var neighbors := _data.graph.get_neighbors(moved.room)
	neighbors.append_array(_data.collapsed.get_neighbors(moved.room))
	var affected := {}
	for room: _ConfigurationGrid2D in layout.values():
		var bounds := _world_bounds(room, 0)
		if not bounds.has_area() or previous.intersects(bounds) or current.intersects(bounds) or neighbors.has(room.room):
			affected[room.room] = room
	return affected

## Configurations are immutable once inserted. A perturbation replaces at most
## one entry, so only ordered pairs incident to that entry need recomputing.
func update_energy(before: Dictionary, after: Dictionary, components: Dictionary[Variant, _EnergyData], previous: float) -> float:
	var changed: Variant
	for id: Variant in after:
		if before[id] != after[id]:
			changed = id
			break
	if changed == null:
		return previous
	var affected := _affected_rooms(after, before[changed], after[changed])
	var energy := 0.0
	for a: _ConfigurationGrid2D in after.values():
		var data: _EnergyData
		if is_same(a.room, changed):
			data = _components(affected, a)
		elif affected.has(a.room):
			data = components[a.room].smart_clone()
			_accumulate(data, a, before[changed], -1)
			_accumulate(data, a, after[changed], 1)
		else:
			data = components[a.room]
		components[a.room] = data
		energy += data.get_energy(10.0 * _data.average_size)
	return energy

func perturb(layout: Dictionary, chain: _EdgarChain) -> void:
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
	var current: _ConfigurationGrid2D = layout[id]
	if not change_shape:
		var space := _data.spaces.get_maximum_intersection(current, _neighbors(layout, id, false))
		if space:
			layout[id] = _ConfigurationGrid2D.new(id, current.room_shape, space.get_random_position(_rng))
			return
	if _data.fixed_shapes.has(id) or _data.shapes[id].size() <= 2:
		return
	var shapes := get_possible_shapes(layout, id, false)
	if not shapes.is_empty():
		layout[id] = _ConfigurationGrid2D.new(id, shapes[_rng.randi_range(0, shapes.size() - 1)], current.position)

func are_different_enough(first: Dictionary, second: Dictionary) -> bool:
	var difference := 0.0
	for a: _ConfigurationGrid2D in first.values():
		if second.has(a.room):
			var b: _ConfigurationGrid2D = second[a.room]
			var distance := _TransformationGrid2D.manhattan_distance(a.center, b.center)
			difference += pow(5.0 * distance / _data.average_size, 2) * (1 if a.room_shape == b.room_shape else 4)
	return 0.4 * difference >= _data.graph.vertices_count
