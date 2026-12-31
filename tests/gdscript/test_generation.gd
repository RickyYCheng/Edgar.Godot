extends RefCounted

const ChainDecompositionConfiguration := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/chain_decomposition_configuration.gd")
const ConfigurationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/configuration_grid_2d.gd")
const ConfigurationSpacesGenerator := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/configuration_spaces_generator.gd")
const ConfigurationSpacesGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/configuration_spaces_grid_2d.gd")
const DoorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_grid_2d.gd")
const DoorSocket := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_socket.gd")
const DoorType := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/door_type.gd")
const EdgarChain := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/chain.gd")
const EdgarLayoutController := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/layout_controller.gd")
const EnergyData := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/energy_data.gd")
const FixedConfigurationConstraint := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/fixed_configuration_constraint.gd")
const GraphBasedGeneratorConfiguration := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/graph_based_generator_configuration.gd")
const LayoutGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const LevelGeometryData := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/level_geometry_data.gd")
const ManualDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/manual_door_mode_grid_2d.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const RecursiveGraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/recursive_graph_based_generator_grid_2d.gd")
const RoomDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_description_grid_2d.gd")
const RoomTemplateGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_template_grid_2d.gd")
const RoomTemplateInstanceGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/spaces/room_template_instance_grid_2d.gd")
const RoomTemplateRepeatMode := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_template_repeat_mode.gd")
const SimpleDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/simple_door_mode_grid_2d.gd")
const SimulatedAnnealingConfiguration := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/simulated_annealing_configuration.gd")
const SimulatedAnnealingConfigurationProvider := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/simulated_annealing_configuration_provider.gd")
const SimulatedAnnealingEventArgs := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/simulated_annealing_event_args.gd")
const TransformationGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/transformation_grid_2d.gd")

const F := preload("fixtures.gd")
const Oracle := preload("layout_oracle.gd")

class KeySocket extends DoorSocket:
	var key: int

	func _init(value: int) -> void:
		key = value

	func is_compatible_with(other: DoorSocket) -> bool:
		return other is KeySocket and other.key == key

class WildSocket extends DoorSocket:
	func is_compatible_with(_other: DoorSocket) -> bool:
		return true

class PreferSecond extends EdgarLayoutController:
	var samples: Array[Vector2i] = []

	func node_energy(_layout: Dictionary, a: ConfigurationGrid2D, _certified: bool = false) -> float:
		samples.append(a.position)
		return 1.0 if samples.size() == 1 else 0.0

class RestrictedSpaces extends ConfigurationSpacesGrid2D:
	var checked := 0

	func have_valid_position(_a: ConfigurationGrid2D, _b: ConfigurationGrid2D) -> bool:
		checked += 1
		return false

func _path(templates: Array[RoomTemplateGrid2D], size: int) -> LevelDescriptionGrid2D:
	var level := LevelDescriptionGrid2D.new()
	var description := RoomDescriptionGrid2D.new(false, templates)
	for id in size:
		level.add_room(id, description)
		if id:
			level.add_connection(id - 1, id)
	return level

func test_candidate_override(check: Callable) -> void:
	var data := LevelGeometryData.new(_path([F.template(6,6)], 2))
	var rng := RandomNumberGenerator.new()
	rng.seed = 438
	var controller := PreferSecond.new(data, GraphBasedGeneratorConfiguration.new(), rng)
	var layout := {}
	var done := controller.add_chain(layout, EdgarChain.new([0,1],0), false)
	check.call(done and controller.samples.size() == 2 and controller.trials == 3, "Override controls early exit")
	check.call(controller.samples.size() == 2 and controller.samples[0] != controller.samples[1]
		and layout[1].position == controller.samples[1], "Greedy placement uses the overridden score")

# Edgar.IntegrationTests/Core/LayoutGenerators/DungeonGeneratorTests
func test_integration(check: Callable) -> void:
	var level := LevelDescriptionGrid2D.new()
	var all := TransformationGrid2D.get_all()
	var simple := SimpleDoorModeGrid2D.new(1,0)
	level.add_room(0,RoomDescriptionGrid2D.new(false,[RoomTemplateGrid2D.new(PolygonGrid2D.get_square(10),simple,"A",-1,all)]))
	level.add_room(1,RoomDescriptionGrid2D.new(false,[RoomTemplateGrid2D.new(PolygonGrid2D.get_rectangle(5,10),simple,"B",-1,all)]))
	level.add_connection(0,1)
	var result := F.generator(level,0).generate_layout()
	check.call(Oracle.valid(level,result) and result.rooms.size() == 2, "SimpleMapDescription")
	var single := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(3),ManualDoorModeGrid2D.new([F.door(0,0,0,1)]),"Single",-1,all)
	level = _path([single],1)
	for i in [1,2]:
		level.add_room(i,level.get_room_description(0))
		level.add_connection(0,i)
	var solver := F.generator(level,0)
	solver.configuration.early_stop_if_iterations_exceeded = 5000
	check.call(not solver.generate_layout() and solver.iterations_count == 5001 and solver.error.contains("Iteration"), "EarlyStoppingWhenIterationsExceeded")
	solver.configuration.early_stop_if_iterations_exceeded = -1
	solver.configuration.early_stop_if_time_exceeded = 3000
	check.call(not solver.generate_layout() and solver.time_total >= 3000 and solver.time_total < 10000 and solver.error.contains("Time"), "EarlyStoppingWhenTimeExceeded")

func test_replay(check: Callable) -> void:
	var level := F.simple()
	var generator := F.generator(level)
	var first := generator.generate_layout()
	var signature := Oracle.signature(first)
	var iterations := generator.iterations_count
	var replay := F.generator(level)
	check.call(Oracle.valid(level, first) and Oracle.signature(replay.generate_layout()) == signature
		and replay.iterations_count == iterations, "Seeded solver replay including door choices")
	var next := generator.generate_layout()
	check.call(Oracle.valid(level, next) and Oracle.signature(next) != signature and Oracle.signature(first) == signature, "Second call advances random stream and preserves result")
	for value in [0,1,7,43,12345]:
		var solver := F.generator(level, value)
		check.call(Oracle.valid(level, solver.generate_layout()), "SimpleExample seed %d: %s" % [value,solver.error])
	var data := LevelGeometryData.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 192
	var controller := EdgarLayoutController.new(data, generator.configuration, rng)
	var chain := EdgarChain.new([0,1,2,3],0,true)
	var layout: Dictionary = {}
	var consistent := controller.add_chain(layout,chain,false)
	var components: Dictionary[Variant, EnergyData] = {}
	var energy := controller.get_energy(layout,components)
	for i in 80:
		var candidate := layout.duplicate()
		controller.perturb(candidate,chain)
		energy = controller.update_energy(layout,candidate,components,energy)
		var rebuilt: Dictionary[Variant, EnergyData] = {}
		var full := controller.get_energy(candidate,rebuilt)
		consistent = consistent and energy == full and components.size() == rebuilt.size()
		for id: Variant in rebuilt:
			var a := components[id]
			var b := rebuilt[id]
			consistent = consistent and a.overlap == b.overlap and a.move_distance == b.move_distance \
				and a.corridor_distance == b.corridor_distance and a.wrong_distance_count == b.wrong_distance_count
		layout = candidate
	check.call(consistent, "Incremental energy equals full recomputation across perturbations")

func test_sample_energy(check: Callable) -> void:
	var corner := PolygonGrid2D.new([Vector2i(-3,-1), Vector2i(-3,5), Vector2i(0,5),
		Vector2i(0,2), Vector2i(4,2), Vector2i(4,-1)])
	var level := _path([RoomTemplateGrid2D.new(corner, SimpleDoorModeGrid2D.new(1,0), "L", -1, [0,1])], 4)
	level.add_room(4, RoomDescriptionGrid2D.new(true, [F.hallway(4)]))
	level.add_connection(0,4)
	level.add_connection(4,3)
	for gap in [0, 1, 3]:
		level.minimum_room_distance = gap
		var data := LevelGeometryData.new(level)
		var controller := EdgarLayoutController.new(data, GraphBasedGeneratorConfiguration.new(), RandomNumberGenerator.new())
		var layout := {
			1: ConfigurationGrid2D.new(1, data.shapes.get(1)[0], Vector2i(30,12)),
			2: ConfigurationGrid2D.new(2, data.shapes.get(2)[1], Vector2i(-3,-5)),
			3: ConfigurationGrid2D.new(3, data.shapes.get(3)[0], Vector2i(-14,1)),
		}
		# Room 1 is a direct neighbor, 3 a corridor neighbor and 2 unrelated.
		# Compare scores, including nonzero scores, rather than just acceptance.
		var placed := layout.values()
		var bounds := controller._placement_bounds(0, placed)
		for shape: RoomTemplateInstanceGrid2D in data.shapes.get(0):
			var candidate := ConfigurationGrid2D.new(0, shape)
			var same := true
			for x in range(-16, 14):
				for y in range(-15, 8):
					candidate.position = Vector2i(x,y)
					var full := controller.node_energy(layout, candidate)
					if controller._sample_energy(placed, bounds, candidate, false) != full:
						same = false
			check.call(same, "Concave sample vs full energy, gap %d rotation %d" % [gap, shape.transformations[0]])

func test_sample_large_coordinates(check: Callable) -> void:
	var level := _path([F.template(6,6)], 3)
	level.minimum_room_distance = 2
	var data := LevelGeometryData.new(level)
	var controller := EdgarLayoutController.new(data, GraphBasedGeneratorConfiguration.new(), RandomNumberGenerator.new())
	for origin: Vector2i in [Vector2i(1000000000,-900000000), Vector2i(-1000000000,900000000)]:
		var layout := {2: ConfigurationGrid2D.new(2, data.shapes.get(2)[0], origin)}
		var placed := layout.values()
		var bounds := controller._placement_bounds(0, placed)
		for x in [5, 6, 7, 8]:
			var candidate := ConfigurationGrid2D.new(0, data.shapes.get(0)[0], origin + Vector2i(x,0))
			var score := controller._sample_energy(placed, bounds, candidate, false)
			check.call(score == controller.node_energy(layout, candidate) and (score == 0) == (x == 8),
				"Large coordinates %s offset %d" % [origin, x])

func test_fixed(check: Callable) -> void:
	var shape := PolygonGrid2D.get_rectangle(6,4).translated(Vector2i(-5,7))
	var template := RoomTemplateGrid2D.new(shape, SimpleDoorModeGrid2D.new(1,1), "Shifted",-1,TransformationGrid2D.get_all())
	var level := _path([template],3)
	level.constraints = [FixedConfigurationConstraint.new(0,template,Vector2i(-14,9),TransformationGrid2D.MIRROR_X),
		FixedConfigurationConstraint.new(1,template,null,TransformationGrid2D.ROTATE_90)]
	var solver := F.generator(level)
	check.call(Oracle.valid(level,solver.generate_layout()), "Fixed anchor and fixed transformation: " + solver.error)
	level.constraints.append(FixedConfigurationConstraint.new(36,template))
	check.call(not solver.generate_layout() and solver.error.contains("unknown"), "Unknown fixed room")
	level.constraints = [FixedConfigurationConstraint.new(0,template,Vector2i.ZERO), FixedConfigurationConstraint.new(1,template,Vector2i.ZERO)]
	check.call(not solver.generate_layout() and solver.error.contains("Fixed rooms"), "Overlapping fixed positions")
	var huge := F.template(65536,65536)
	var overflow := _path([huge],2)
	overflow.constraints = [FixedConfigurationConstraint.new(0,huge,Vector2i.ZERO), FixedConfigurationConstraint.new(1,huge,Vector2i.ZERO)]
	var large_solver := F.generator(overflow)
	check.call(not large_solver.generate_layout() and large_solver.error.contains("Fixed rooms"), "Fixed overlap of 2^32 cells")
	var hall := F.hallway(2)
	var basic := F.template(5,5)
	level = _path([basic],1)
	level.add_room(1,RoomDescriptionGrid2D.new(true,[hall]))
	level.add_room(2,level.get_room_description(0))
	level.add_connection(0,1)
	level.add_connection(1,2)
	level.constraints = [FixedConfigurationConstraint.new(1,hall,Vector2i(5,2))]
	solver = F.generator(level)
	check.call(not solver.generate_layout() and solver.error.contains("fixed neighbors"), "Fixed corridor requires fixed endpoints")
	level.constraints.append(FixedConfigurationConstraint.new(0,basic,Vector2i.ZERO))
	level.constraints.append(FixedConfigurationConstraint.new(2,basic,Vector2i(7,0)))
	check.call(Oracle.valid(level,solver.generate_layout()), "Fully fixed chain")
	level.minimum_room_distance = 3
	check.call(not solver.generate_layout() and solver.error.contains("Fixed rooms"), "Minimum distance applies across corridors")
	level = _path([basic],1)
	level.add_room(1,RoomDescriptionGrid2D.new(true,[F.hallway(7)]))
	level.add_room(2,level.get_room_description(0))
	level.add_room(3,level.get_room_description(0))
	level.add_connection(0,1)
	level.add_connection(1,2)
	level.add_connection(0,3)
	level.constraints = [FixedConfigurationConstraint.new(0,basic,Vector2i.ZERO), FixedConfigurationConstraint.new(2,basic,Vector2i(12,0)),
		FixedConfigurationConstraint.new(3,basic,Vector2i(5,0))]
	var events: Array[int] = []
	solver = F.generator(level)
	solver.configuration.early_stop_if_iterations_exceeded = 30
	solver.on_simulated_annealing_event.connect(func(event: SimulatedAnnealingEventArgs) -> void: events.append(event.type))
	check.call(not solver.generate_layout() and solver.error.contains("Iteration") and events.has(SimulatedAnnealingEventArgs.Type.STAGE_TWO_FAILURE), "Stage two rejects a blocked corridor")

func test_repeat(check: Callable) -> void:
	var a := F.template(6,6,[0,1])
	var b := F.template(6,6,[0,1])
	var level := _path([a,b],3)
	var solver := F.generator(level)
	solver.configuration.throw_if_repeat_mode_not_satisfied = true
	check.call(not solver.generate_layout() and solver.error.contains("repeat mode"), "Strict NoRepeat")
	level.room_template_repeat_mode_override = RoomTemplateRepeatMode.NO_IMMEDIATE
	var layout := solver.generate_layout()
	check.call(Oracle.valid(level,layout) and layout.rooms[0].room_template == layout.rooms[2].room_template
		and layout.rooms[1].room_template != layout.rooms[0].room_template, "NoImmediate and template identity")
	level.room_template_repeat_mode_override = RoomTemplateRepeatMode.INHERIT
	solver.configuration.throw_if_repeat_mode_not_satisfied = false
	layout = solver.generate_layout()
	check.call(Oracle.valid(level,layout) and layout.rooms[1].room_template != layout.rooms[2].room_template, "NoRepeat relaxes to NoImmediate")
	var one := _path([a],3)
	var strict := F.generator(one)
	strict.configuration.throw_if_repeat_mode_not_satisfied = true
	a.repeat_mode = RoomTemplateRepeatMode.ALLOW_REPEAT
	check.call(Oracle.valid(one,strict.generate_layout()), "Template repeat mode overrides default")
	one.room_template_repeat_mode_override = RoomTemplateRepeatMode.NO_REPEAT
	check.call(not strict.generate_layout() and strict.error.contains("repeat mode"), "Level override wins over template")

func test_directed(check: Callable) -> void:
	var left := KeySocket.new(9)
	var right := KeySocket.new(9)
	var mode := ManualDoorModeGrid2D.new([DoorGrid2D.new(Vector2i(0,2),Vector2i(0,3),left,DoorType.ENTRANCE),
		DoorGrid2D.new(Vector2i(5,2),Vector2i(5,3),right,DoorType.EXIT)])
	var basic := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(5), mode)
	var level := _path([basic],3)
	var solver := F.generator(level)
	var layout := solver.generate_layout()
	check.call(Oracle.valid(level,layout) and layout.get_room(2).position - layout.get_room(0).position == Vector2i(10,0), "Directed line of matched sockets")
	right.key = 4
	check.call(not solver.generate_layout() and solver.error.contains("compatible doors"), "Incompatible sockets")
	mode.doors[1].socket = WildSocket.new()
	check.call(not solver.generate_layout() and solver.error.contains("symmetric"), "Asymmetric sockets")
	mode.doors[1].socket = left
	var hall := F.hallway(3)
	var doors := hall.doors as ManualDoorModeGrid2D
	doors.doors[0].type = DoorType.ENTRANCE
	doors.doors[1].type = DoorType.EXIT
	doors.doors[0].socket = left
	doors.doors[1].socket = left
	level = _path([basic],1)
	level.add_room(1, RoomDescriptionGrid2D.new(true,[hall]))
	level.add_room(2, level.get_room_description(0))
	level.add_connection(0,1)
	level.add_connection(1,2)
	solver = F.generator(level)
	solver.configuration.optimize_corridor_constraints = true
	layout = solver.generate_layout()
	check.call(Oracle.valid(level,layout) and layout.get_room(2).position - layout.get_room(0).position == Vector2i(8,0), "Directed corridor with sockets")
	var invalid := _path([basic],1)
	invalid.add_room(1,level.get_room_description(1))
	invalid.add_room(2,level.get_room_description(2))
	invalid.add_connection(0,1)
	invalid.add_connection(2,1)
	check.call(not invalid.get_graph(true,true) and not F.generator(invalid).generate_layout(), "Invalid corridor orientation")
	var zero := _path([RoomTemplateGrid2D.new(PolygonGrid2D.get_square(5),SimpleDoorModeGrid2D.new(0,1))],2)
	layout = F.generator(zero).generate_layout()
	check.call(Oracle.valid(zero,layout) and layout.rooms[0].doors[0].door_line.length == 0, "Zero length door pair")

func test_stopping(check: Callable) -> void:
	var empty := LevelDescriptionGrid2D.new()
	check.call(not F.generator(empty).generate_layout(), "Empty graph")
	var single := _path([F.template(4,4)],1)
	check.call(Oracle.valid(single,F.generator(single).generate_layout()), "Single room")
	single.add_room(1,single.get_room_description(0))
	check.call(not F.generator(single).generate_layout(), "Disconnected graph")
	var level := F.simple()
	var solver := F.generator(level)
	solver.configuration.early_stop_if_iterations_exceeded = 0
	check.call(not solver.set_cancellation_token(func() -> bool: return true), "Cannot combine early stop and token")
	check.call(not solver.generate_layout() and solver.iterations_count == 1 and solver.error.contains("Iteration"), "Iteration stop is strict greater-than")
	solver.configuration.early_stop_if_iterations_exceeded = -1
	solver.set_cancellation_token(func() -> bool: return true)
	check.call(not solver.generate_layout() and solver.iterations_count == 0 and solver.error == "Cancelled.", "Cancellation")
	solver.configuration.early_stop_if_iterations_exceeded = 3000
	check.call(Oracle.valid(level,solver.generate_layout()) and solver.error.is_empty(), "Reuse after cancellation")
	var box := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(5),ManualDoorModeGrid2D.new([F.door(0,2,0,3),F.door(5,2,5,3)]))
	var impossible := _path([box],3)
	impossible.add_connection(2,0)
	solver = F.generator(impossible)
	solver.configuration.early_stop_if_iterations_exceeded = 15
	var events: Array[int] = []
	solver.on_simulated_annealing_event.connect(func(event: SimulatedAnnealingEventArgs) -> void: events.append(event.type))
	solver.configuration.simulated_annealing_configuration = SimulatedAnnealingConfigurationProvider.new(SimulatedAnnealingConfiguration.new(2,3,6,1))
	check.call(not solver.generate_layout() and solver.iterations_count == 16 and events.has(SimulatedAnnealingEventArgs.Type.OUT_OF_ITERATIONS), "Impossible cycle exhausts schedules and restarts")

func test_chains(check: Callable) -> void:
	var level := F.simple()
	level.add_room(4,level.get_room_description(0))
	level.add_connection(0,4)
	var solver := F.generator(level)
	solver.configuration.chains = [EdgarChain.new([0,1,2,3],0,true), EdgarChain.new([4],1)]
	var settings := SimulatedAnnealingConfiguration.new()
	settings.handle_trees_greedily = false
	solver.configuration.simulated_annealing_configuration = SimulatedAnnealingConfigurationProvider.new([settings,settings])
	var partials: Array[LayoutGrid2D] = []
	var perturbations: Array[int] = []
	var valid: Array[LayoutGrid2D] = []
	solver.on_perturbed.connect(func(layout: LayoutGrid2D) -> void: perturbations.append(layout.rooms.size()))
	solver.on_partial_valid.connect(func(layout: LayoutGrid2D) -> void: partials.append(layout))
	solver.on_valid.connect(func(layout: LayoutGrid2D) -> void: valid.append(layout))
	var result := solver.generate_layout()
	check.call(Oracle.valid(level,result) and partials.size() >= 2 and partials.front().rooms.size() == 4 and partials.back().rooms.size() == 5
		and valid.size() == 1 and valid[0] != result and Oracle.valid(level, valid[0])
		and partials.back() != valid[0] and perturbations.size() == solver.iterations_count, "Custom chains, provider and signal snapshots")
	var copy := solver.configuration.smart_clone()
	copy.chains[0].nodes.append(4)
	check.call(solver.configuration.chains[0].nodes.size() == 4 and not copy.simulated_annealing_configuration.get_configuration(0).handle_trees_greedily, "Configuration clone")
	solver.configuration = copy
	check.call(not solver.generate_layout() and solver.error.contains("repeated"), "Duplicate custom chain room")
	var level_with_tree := _path([F.template(6,6)],13)
	var tree := F.generator(level_with_tree)
	tree.configuration.chain_decomposition_configuration.max_tree_size = 3
	tree.configuration.chain_decomposition_configuration.tree_component_strategy = ChainDecompositionConfiguration.TreeComponentStrategy.DEPTH_FIRST
	check.call(Oracle.valid(level_with_tree,tree.generate_layout()) and tree.iterations_count >= 10, "Bounded DFS tree chains")
	var corridors := F.corridors()
	var mapping := ConfigurationSpacesGenerator.new().get_nodes_to_corridor_mapping(corridors)
	check.call(mapping.size() == 26 and mapping[[0,1]] == corridors.get_room_description(13) and mapping[[1,0]] == mapping[[0,1]], "Bidirectional corridor mapping")

func test_recursive(check: Callable) -> void:
	var level := _path([F.template(8,8)],6)
	level.clusters = [[0,1],[2,3],[4,5]]
	var generator := RecursiveGraphBasedGeneratorGrid2D.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	generator.inject_random_generator(rng)
	generator.configuration.early_stop_if_iterations_exceeded = 30
	var events: Array[String] = []
	generator.on_perturbed.connect(func(layout: LayoutGrid2D) -> void: events.append("start:%d" % layout.rooms.size()))
	generator.on_partial_valid.connect(func(_layout: LayoutGrid2D) -> void: events.append("partial"))
	generator.on_simulated_annealing_event.connect(func(_event: SimulatedAnnealingEventArgs) -> void: events.append("inner"))
	generator.on_valid.connect(func(layout: LayoutGrid2D) -> void: events.append("valid:%d" % layout.rooms.size()))
	var result := generator.generate_layout()
	check.call(Oracle.valid(level,result) and events == ["start:0","start:2","start:4","valid:6"]
		and generator.iterations_count == 3, "Recursive cluster replacement: %s %s" % [generator.error, events])
	level.clusters = [[0,1],[1,2,3,4,5]]
	check.call(not generator.generate_layout() and generator.error.contains("duplicate"), "Duplicate cluster room")


func test_full_layout_scan_against_every_ordered_pair(check: Callable) -> void:
	var level := F.corridors()
	var rng := RandomNumberGenerator.new()
	rng.seed = 492
	for gap in [0, 1, 3]:
		level.minimum_room_distance = gap
		var data := LevelGeometryData.new(level)
		var controller := EdgarLayoutController.new(data, GraphBasedGeneratorConfiguration.new(), rng)
		var consistent := true
		for sample in 12:
			var layout := {}
			for id: int in data.graph.vertices:
				var shapes := data.shapes[id]
				var position := Vector2i(rng.randi_range(-20,20), rng.randi_range(-16,16))
				if sample == 0:
					position.x += 1 << 29
				layout[id] = ConfigurationGrid2D.new(id, shapes[rng.randi_range(0, shapes.size() - 1)], position)
			var actual: Dictionary[Variant, EnergyData] = {}
			var total := controller.get_energy(layout, actual)
			var expected := 0.0
			for room: ConfigurationGrid2D in layout.values():
				var a := controller._components(layout, room)
				var b := actual[room.room]
				consistent = consistent and a.overlap == b.overlap and a.move_distance == b.move_distance \
						and a.corridor_distance == b.corridor_distance and a.wrong_distance_count == b.wrong_distance_count
				expected += a.get_energy(10.0 * data.average_size)
			consistent = consistent and total == expected
		check.call(consistent, "Full scan preserves overlaps, direct doors and collapsed corridors at distance %d" % gap)


func test_intersection_scoring(check: Callable) -> void:
	var level := _path([F.template(6, 6)], 2)
	level.add_room(2, RoomDescriptionGrid2D.new(true, [F.hallway(2)]))
	level.add_room(3, level.get_room_description(0))
	level.add_connection(0, 2)
	level.add_connection(2, 3)
	for gap in [0, 3]:
		level.minimum_room_distance = gap
		var data := LevelGeometryData.new(level)
		for x in [8, 40]:
			var layout := {
				1: ConfigurationGrid2D.new(1, data.shapes[1][0], Vector2i(-6, 0)),
				3: ConfigurationGrid2D.new(3, data.shapes[3][0], Vector2i(x, 0)),
			}
			var rng := RandomNumberGenerator.new()
			rng.seed = 12
			var controller := EdgarLayoutController.new(data, GraphBasedGeneratorConfiguration.new(), rng)
			var p := EdgarLayoutController.Placement.new()
			controller.advance_placement(p, layout, 0, false)
			var same := not p.positions.is_empty() and p.satisfied.size() == (2 if x == 8 else 0)
			for position in p.positions:
				p.candidate.position = position
				var full := controller.node_energy(layout, p.candidate)
				var score := controller._sample_energy(p.placed, p.bounds, p.candidate, false, p.satisfied)
				same = same and full == score
			check.call(same, "Direct and corridor intersection at x=%d, gap=%d" % [x, gap])

	# A custom provider can reject a geometrically valid door.
	var data := LevelGeometryData.new(level)
	var restricted := RestrictedSpaces.new(level, data.shapes, false)
	data.spaces = restricted
	var controller := EdgarLayoutController.new(data, GraphBasedGeneratorConfiguration.new(), RandomNumberGenerator.new())
	var layout := {1: ConfigurationGrid2D.new(1, data.shapes[1][0])}
	controller.add_room(layout, 0, false)
	check.call(restricted.checked > 1 and restricted.checked == controller.trials,
		"Every sample reaches a custom position constraint")


func test_moving_between_groups(check: Callable) -> void:
	var level := F.corridors()
	var settings := GraphBasedGeneratorConfiguration.new()
	for gap in [0, 2, 5]:
		level.minimum_room_distance = gap
		var data := LevelGeometryData.new(level)
		var controller := EdgarLayoutController.new(data, settings, RandomNumberGenerator.new())
		# Rooms 0 and 1 connect through 13. Rooms 3 and 12 can overlap
		# opposite ends of the move without a direct connection to 0.
		var layout := {}
		var positions := {0: 0, 1: 10, 13: 8, 3: -4, 12: 36, 7: 160}
		for id: int in positions:
			layout[id] = ConfigurationGrid2D.new(id, data.shapes[id][0], Vector2i(positions[id], 0))
		var components: Dictionary[Variant, EnergyData] = {}
		var energy := controller.get_energy(layout, components)
		var consistent := true
		for move in [[0, 32], [0, 1], [13, 91], [13, 8], [0, 1 << 29], [0, 0]]:
			var next := layout.duplicate()
			var id: int = move[0]
			next[id] = ConfigurationGrid2D.new(id, data.shapes[id][0], Vector2i(move[1], 0))
			energy = controller.update_energy(layout, next, components, energy)
			var expected := 0.0
			for room: ConfigurationGrid2D in next.values():
				var full := controller._components(next, room)
				var current := components[room.room]
				consistent = consistent and full.overlap == current.overlap and full.move_distance == current.move_distance \
					and full.corridor_distance == current.corridor_distance and full.wrong_distance_count == current.wrong_distance_count
				expected += full.get_energy(10.0 * data.average_size)
			consistent = consistent and energy == expected
			layout = next
		check.call(consistent, "Moves preserve overlap, spacing and long-range door scores at gap %d" % gap)
