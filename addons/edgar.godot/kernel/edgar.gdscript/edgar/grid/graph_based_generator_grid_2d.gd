class_name GraphBasedGeneratorGrid2D
extends RefCounted

signal on_perturbed(layout: LayoutGrid2D)
signal on_partial_valid(layout: LayoutGrid2D)
signal on_valid(layout: LayoutGrid2D)
signal on_simulated_annealing_event(event: SimulatedAnnealingEventArgs)

const Event := SimulatedAnnealingEventArgs.Type

var time_total := 0
var iterations_count := 0
var error := ""
var configuration: GraphBasedGeneratorConfiguration
var _level: LevelDescriptionGrid2D
var _data: LevelGeometryData
var _chains: Array[EdgarChain]
var _controller: EdgarLayoutController
var _converter: BasicLayoutConverterGrid2D
var _rng := RandomNumberGenerator.new()
var _token: Callable
var _start: int
var _running := false

func _init(level_description: LevelDescriptionGrid2D, settings: GraphBasedGeneratorConfiguration = null) -> void:
	_level = level_description
	configuration = settings if settings else GraphBasedGeneratorConfiguration.new()

func inject_random_generator(random: RandomNumberGenerator) -> void:
	if not _running and random:
		_rng = random

func set_cancellation_token(token: Callable) -> bool:
	if _running or (token.is_valid() and _early_stop_enabled()):
		error = "Cancellation and early stopping cannot be combined or changed during generation."
		return false
	_token = token
	return true

func _early_stop_enabled() -> bool:
	return configuration.early_stop_if_iterations_exceeded >= 0 or configuration.early_stop_if_time_exceeded >= 0

func generate_layout() -> LayoutGrid2D:
	if _running:
		error = "Recursive generation on the same instance is not supported."
		return null
	_running = true
	iterations_count = 0
	time_total = 0
	error = _setup()
	var result: LayoutGrid2D
	if error.is_empty():
		_start = Time.get_ticks_msec()
		var layout: Dictionary = _data.fixed.duplicate() if _chains.is_empty() and not _stopped() else {}
		while layout.is_empty() and not _stopped():
			layout = _evolve(_data.fixed.duplicate(), 0)
		time_total = Time.get_ticks_msec() - _start
		if not layout.is_empty() and error.is_empty():
			if layout.size() != _data.graph.vertices_count or _controller.get_energy(layout) != 0:
				error = "Invalid final layout."
			else:
				result = _publish_valid(layout)
	_running = false
	return result

## Each conversion owns its rooms, outlines and door pairs. Template definitions,
## sockets and user-provided IDs retain their input identity.
func _publish_valid(layout: Dictionary) -> LayoutGrid2D:
	if on_valid.has_connections():
		var snapshot := _converter.convert(layout)
		if not snapshot:
			error = _converter.error
			return null
		on_valid.emit(snapshot)
	var result := _converter.convert(layout)
	if not result:
		error = _converter.error
	return result

func _setup() -> String:
	if _token.is_valid() and _early_stop_enabled():
		return "Cancellation and early stopping cannot be combined."
	if not configuration.simulated_annealing_configuration or configuration.simulated_annealing_max_branching < 1:
		return "Invalid annealing settings."
	_data = LevelGeometryData.new(_level)
	if not _data.error.is_empty():
		return _data.error
	_chains = _make_chains()
	if not _data.error.is_empty():
		return _data.error
	for chain in _chains:
		var settings := configuration.simulated_annealing_configuration.get_configuration(chain.number)
		if not settings or settings.cycles < 1 or settings.trials_per_cycle < 1 or settings.max_iterations_without_success < 0 or settings.max_stage_two_failures < 0:
			return "Invalid or missing annealing settings for chain %d." % chain.number
	_controller = EdgarLayoutController.new(_data, configuration, _rng)
	_converter = BasicLayoutConverterGrid2D.new(_data, _rng)
	if _controller.get_energy(_data.fixed) != 0:
		return "Fixed rooms violate placement constraints."
	return _data.spaces.error

func _make_chains() -> Array[EdgarChain]:
	return _data.get_chains(configuration)

func _check_clock() -> bool:
	return iterations_count % 100 == 0

func _stopped() -> bool:
	if not error.is_empty():
		return true
	if not _controller.error.is_empty():
		error = _controller.error
	elif not _data.spaces.error.is_empty():
		error = _data.spaces.error
	elif _token.is_valid() and _token.call():
		error = "Cancelled."
		_token = Callable()
	elif configuration.early_stop_if_iterations_exceeded >= 0 and iterations_count > configuration.early_stop_if_iterations_exceeded:
		error = "Iteration limit exceeded."
	elif configuration.early_stop_if_time_exceeded >= 0 and _check_clock() and Time.get_ticks_msec() - _start > configuration.early_stop_if_time_exceeded:
		error = "Time limit exceeded."
	return not error.is_empty()

func _perturbed(layout: Dictionary) -> bool:
	iterations_count += 1
	if on_perturbed.has_connections():
		on_perturbed.emit(_converter.convert(layout, false))
	return _stopped()

func _event(kind: SimulatedAnnealingEventArgs.Type, chain: EdgarChain, iterations: int, previous: int, generated: int) -> void:
	if on_simulated_annealing_event.has_connections():
		on_simulated_annealing_event.emit(SimulatedAnnealingEventArgs.new(kind, chain.number, iterations, previous, generated))

func _descend(layout: Dictionary, depth: int) -> Dictionary:
	if _stopped():
		return {}
	if depth + 1 == _chains.size():
		return layout
	return _evolve(layout, depth + 1)

func _greedy(initial: Dictionary, depth: int, chain: EdgarChain) -> Dictionary:
	var iterations := 0
	var previous := 0
	for attempt in 2:
		var layout := initial.duplicate()
		if not _controller.add_chain(layout, chain, false):
			return {}
		iterations += _controller.trials
		if _perturbed(layout):
			return {}
		if _controller.get_energy(layout) == 0 and _controller.add_chain(layout, chain, true):
			if _perturbed(layout):
				return {}
			_event(Event.LAYOUT_GENERATED, chain, iterations, previous, -1)
			previous = iterations
			var result := _descend(layout, depth)
			if not result.is_empty() or _stopped():
				return result
		_event(Event.OUT_OF_ITERATIONS, chain, iterations, previous, -1)
		previous = iterations
	return {}

func _should_restart(failures: int) -> bool:
	return (failures > 8 and _rng.randi_range(0, 1) == 0) or (failures > 6 and _rng.randi_range(0, 2) == 0) \
		or (failures > 4 and _rng.randi_range(0, 4) == 0) or (failures > 2 and _rng.randi_range(0, 6) == 0)

## Depth-first planner: each recursive call suspends its parent's annealing
## schedule until the child succeeds or exhausts its alternatives.
func _evolve(initial: Dictionary, depth: int) -> Dictionary:
	var chain := _chains[depth]
	var settings := configuration.simulated_annealing_configuration.get_configuration(chain.number)
	if not chain.is_from_face and settings.handle_trees_greedily:
		return _greedy(initial, depth, chain)
	var current := initial.duplicate()
	if not _controller.add_chain(current, chain, false):
		return {}
	var components: Dictionary[Variant, EnergyData] = {}
	var energy := _controller.get_energy(current, components)
	var temperature := -1.0 / log(0.2)
	var ratio := pow((-1.0 / log(0.01)) / temperature, 1.0 / maxi(1, settings.cycles - 1))
	var average := 0.0
	var accepted := 1
	var successes: Array[Dictionary] = []
	var failures := 0
	var stage_two_failures := 0
	var iterations := 0
	var previous := 0
	for cycle in settings.cycles:
		if _should_restart(failures):
			_event(Event.RANDOM_RESTART, chain, iterations, previous, successes.size())
			return {}
		if iterations - previous > settings.max_iterations_without_success or stage_two_failures > settings.max_stage_two_failures:
			break
		var generated := false
		for trial in settings.trials_per_cycle:
			if _stopped():
				return {}
			if stage_two_failures > settings.max_stage_two_failures:
				break
			iterations += 1
			var candidate := current.duplicate()
			_controller.perturb(candidate, chain)
			var updated := components.duplicate()
			var next := _controller.update_energy(current, candidate, updated, energy)
			if _perturbed(candidate):
				return {}
			if next == 0 and _different(candidate, successes):
				var completed := candidate.duplicate()
				if _controller.add_chain(completed, chain, true):
					successes.append(completed)
					generated = true
					if on_partial_valid.has_connections():
						on_partial_valid.emit(_converter.convert(completed))
					_event(Event.LAYOUT_GENERATED, chain, iterations, previous, successes.size())
					var result := _descend(completed, depth)
					if not result.is_empty() or _stopped():
						return result
					previous = iterations
					stage_two_failures = 0
					if successes.size() >= configuration.simulated_annealing_max_branching:
						return {}
				else:
					stage_two_failures += 1
					_event(Event.STAGE_TWO_FAILURE, chain, iterations, previous, successes.size())
			var delta := next - energy
			if delta > 0 and iterations == 1:
				average = delta * 15.0
			if delta <= 0 or (average > 0 and _rng.randf() < exp(-delta / (average * temperature))):
				accepted += 1
				average += (absf(delta) - average) / accepted
				current = candidate
				components = updated
				energy = next
		if not generated:
			failures += 1
		temperature *= ratio
	_event(Event.OUT_OF_ITERATIONS, chain, iterations, previous, successes.size())
	return {}

func _different(candidate: Dictionary, successes: Array[Dictionary]) -> bool:
	for previous in successes:
		if not _controller.are_different_enough(candidate, previous):
			return false
	return true
