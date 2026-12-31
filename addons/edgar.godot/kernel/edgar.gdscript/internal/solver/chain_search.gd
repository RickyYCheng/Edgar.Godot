extends RefCounted

const _EdgarChain := preload("chain.gd")
const _EdgarLayoutController := preload("layout_controller.gd")
const _EnergyData := preload("energy_data.gd")
const _GraphBasedGeneratorConfig := preload("graph_based_generator_config.gd")
const _SimulatedAnnealingConfig := preload("simulated_annealing_config.gd")
const _SimulatedAnnealingEventArgs := preload("simulated_annealing_event_args.gd")

## One suspended chain in a depth-first search. The parent keeps its temperature,
## candidate and RNG position while a child tries to extend the layout.

signal perturbed(layout: Dictionary)
signal partial_valid(layout: Dictionary)
signal annealed(kind: _SimulatedAnnealingEventArgs._Type, chain: _EdgarChain, iterations: int, previous: int, generated: int)

enum _Result { MORE, FOUND, EXHAUSTED }
enum Phase { ROOMS, CHECK_ROOMS, CORRIDORS, REPORT, RETRY_TREE, CYCLE, TRIAL, CHECK_TRIAL, ACCEPT, BACKTRACK }
const Event := _SimulatedAnnealingEventArgs._Type

var result: Dictionary
var _phase := Phase.ROOMS
var _initial: Dictionary
var _chain: _EdgarChain
var _controller: _EdgarLayoutController
var _annealing_config: _SimulatedAnnealingConfig
var _rng: RandomNumberGenerator
var _branching: int
var _greedy: bool
var _cursor := 0
var _placement: _EdgarLayoutController._Placement
var _attempt := 0
var _trials := 0

var _current: Dictionary
var _components: Dictionary[Variant, _EnergyData] = {}
var _scan: _EdgarLayoutController._EnergyScan
var _energy := 0.0
var _candidate: Dictionary
var _updated: Dictionary[Variant, _EnergyData]
var _next := 0.0
var _temperature := -1.0 / log(0.2)
var _ratio: float
var _average := 0.0
var _accepted := 1
var _successes: Array[Dictionary] = []
var _failures := 0
var _stage_two_failures := 0
var _iterations := 0
var _previous := 0
var _cycle := 0
var _trial := 0
var _generated := false

func _init(initial: Dictionary, chain: _EdgarChain, controller: _EdgarLayoutController,
		config: _GraphBasedGeneratorConfig, rng: RandomNumberGenerator) -> void:
	_initial = initial
	_current = initial.duplicate()
	_chain = chain
	_controller = controller
	_rng = rng
	_annealing_config = config.annealing_config_provider.get_config(chain.number)
	_branching = config.simulated_annealing_max_branching
	_greedy = not chain.is_from_face and _annealing_config.handle_trees_greedily
	_ratio = pow((-1.0 / log(0.01)) / _temperature, 1.0 / maxi(1, _annealing_config.cycles - 1))

## Advance to the next safe point. At most one perturbation is observable per call.
func advance() -> _Result:
	match _phase:
		Phase.ROOMS:
			if _cursor < _chain.nodes.size():
				if not _place(_current, false):
					return _Result.MORE
				if not _placement.success:
					return _Result.EXHAUSTED
				_trials += _placement.trials
				_placement = null
			else:
				_phase = Phase.CHECK_ROOMS
				if _greedy:
					_iterations += _trials
					perturbed.emit(_current)
		Phase.CHECK_ROOMS:
			if not _scan:
				_scan = _controller._start_scan(_current, _components)
			if not _controller._scan_row(_scan):
				return _Result.MORE
			_energy = _scan.energy
			_scan = null
			if not _greedy:
				_phase = Phase.CYCLE
			elif _energy == 0:
				_complete(_current)
			else:
				_phase = Phase.RETRY_TREE
		Phase.CORRIDORS:
			if _cursor < _chain.nodes.size():
				if not _place(result, true):
					return _Result.MORE
				if not _placement.success:
					if _greedy:
						_phase = Phase.RETRY_TREE
					else:
						_stage_two_failures += 1
						_event(Event.STAGE_TWO_FAILURE)
						_phase = Phase.ACCEPT
				_placement = null
			else:
				_phase = Phase.REPORT
				if _greedy:
					perturbed.emit(result)
		Phase.REPORT:
			if _greedy:
				_phase = Phase.RETRY_TREE
			else:
				_successes.append(result)
				_generated = true
				partial_valid.emit(result)
				_phase = Phase.BACKTRACK
			_event(Event.LAYOUT_GENERATED)
			_previous = _iterations
			return _Result.FOUND
		Phase.RETRY_TREE:
			_event(Event.OUT_OF_ITERATIONS)
			_previous = _iterations
			_attempt += 1
			if _attempt == 2:
				return _Result.EXHAUSTED
			_current = _initial.duplicate()
			_cursor = 0
			_trials = 0
			_phase = Phase.ROOMS
		Phase.CYCLE:
			if _cycle < _annealing_config.cycles and _should_restart():
				_event(Event.RANDOM_RESTART)
				return _Result.EXHAUSTED
			if _cycle >= _annealing_config.cycles or _iterations - _previous > _annealing_config.max_iterations_without_success \
					or _stage_two_failures > _annealing_config.max_stage_two_failures:
				_event(Event.OUT_OF_ITERATIONS)
				return _Result.EXHAUSTED
			_generated = false
			_trial = 0
			_phase = Phase.TRIAL
		Phase.TRIAL:
			if _trial >= _annealing_config.trials_per_cycle or _stage_two_failures > _annealing_config.max_stage_two_failures:
				if not _generated:
					_failures += 1
				_temperature *= _ratio
				_cycle += 1
				_phase = Phase.CYCLE
			else:
				_iterations += 1
				_trial += 1
				_candidate = _current.duplicate()
				_controller.perturb(_candidate, _chain)
				_updated = _components.duplicate()
				_next = _controller.update_energy(_current, _candidate, _updated, _energy)
				_phase = Phase.CHECK_TRIAL
				perturbed.emit(_candidate)
		Phase.CHECK_TRIAL:
			if _next == 0 and _different():
				_complete(_candidate.duplicate())
			else:
				_phase = Phase.ACCEPT
		Phase.BACKTRACK:
			_stage_two_failures = 0
			if _successes.size() >= _branching:
				return _Result.EXHAUSTED
			_phase = Phase.ACCEPT
		Phase.ACCEPT:
			var delta := _next - _energy
			if delta > 0 and _iterations == 1:
				_average = delta * 15.0
			if delta <= 0 or (_average > 0 and _rng.randf() < exp(-delta / (_average * _temperature))):
				_accepted += 1
				_average += (absf(delta) - _average) / _accepted
				_current = _candidate
				_components = _updated
				_energy = _next
			_phase = Phase.TRIAL
	return _Result.MORE

func _place(layout: Dictionary, corridor: bool) -> bool:
	if not _placement:
		_placement = _EdgarLayoutController._Placement.new()
	if not _controller.advance_placement(_placement, layout, _chain.nodes[_cursor], corridor):
		return false
	_cursor += 1
	return true

func _complete(layout: Dictionary) -> void:
	result = layout
	_cursor = 0
	_phase = Phase.CORRIDORS

func _event(kind: _SimulatedAnnealingEventArgs._Type) -> void:
	annealed.emit(kind, _chain, _iterations, _previous, -1 if _greedy else _successes.size())

func _should_restart() -> bool:
	return (_failures > 8 and _rng.randi_range(0, 1) == 0) or (_failures > 6 and _rng.randi_range(0, 2) == 0) \
		or (_failures > 4 and _rng.randi_range(0, 4) == 0) or (_failures > 2 and _rng.randi_range(0, 6) == 0)

func _different() -> bool:
	for previous in _successes:
		if not _controller.are_different_enough(_candidate, previous):
			return false
	return true
