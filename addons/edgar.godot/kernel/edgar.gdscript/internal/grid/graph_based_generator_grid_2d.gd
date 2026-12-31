extends RefCounted

const BasicLayoutConverterGrid2D := preload("../solver/basic_layout_converter_grid_2d.gd")
const EdgarChain := preload("../solver/chain.gd")
const EdgarLayoutController := preload("../solver/layout_controller.gd")
const GraphBasedGeneratorConfiguration := preload("../solver/graph_based_generator_configuration.gd")
const LayoutGrid2D := preload("layout_grid_2d.gd")
const LevelDescriptionGrid2D := preload("level_description_grid_2d.gd")
const LevelGeometryData := preload("../solver/level_geometry_data.gd")
const SimulatedAnnealingEventArgs := preload("../solver/simulated_annealing_event_args.gd")

signal on_perturbed(layout: LayoutGrid2D)
signal on_partial_valid(layout: LayoutGrid2D)
signal on_valid(layout: LayoutGrid2D)
signal on_simulated_annealing_event(event: SimulatedAnnealingEventArgs)

const _ChainSearch := preload("../solver/chain_search.gd")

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
var _running := false
var _advancing := false
var _pending_cancel := false
var _status := "idle"
var _active_usec := 0
var _slice_start := 0
var _deadline := 0
var _remaining := 0
var _path: Array[_ChainSearch] = []
var _validation: EdgarLayoutController._EnergyScan
var _build: BasicLayoutConverterGrid2D._Build
var _build_rng_state: int
var _valid_snapshot: LayoutGrid2D
var _result: LayoutGrid2D

func _init(level_description: LevelDescriptionGrid2D, settings: GraphBasedGeneratorConfiguration = null) -> void:
	_level = level_description
	configuration = settings if settings else GraphBasedGeneratorConfiguration.new()

func inject_random_generator(random: RandomNumberGenerator) -> void:
	if not _running and random:
		_rng = random

func set_cancellation_token(token: Callable) -> bool:
	if _running:
		return false
	if token.is_valid() and _early_stop_enabled():
		error = "Cancellation and early stopping cannot be combined."
		return false
	_token = token
	return true

func _early_stop_enabled() -> bool:
	return configuration.early_stop_if_iterations_exceeded >= 0 or configuration.early_stop_if_time_exceeded >= 0

func generate_layout() -> LayoutGrid2D:
	if not begin_generation():
		return null
	var report := step(0x7fffffff, 0)
	while not report.done:
		report = step(0x7fffffff, 0)
	return report.layout

func begin_generation() -> bool:
	if _running or _advancing:
		return false
	_running = true
	_pending_cancel = false
	_status = "running"
	_active_usec = 0
	iterations_count = 0
	time_total = 0
	error = ""
	return true

func is_generating() -> bool:
	return _running

func cancel_generation() -> void:
	if not _running:
		return
	_stop("cancelled", "Cancelled.")
	if not _advancing:
		_release()
		_pending_cancel = true

## Advance one cooperative slice. The iteration cap is exact. The time limit
## is checked between operations and zero disables the slice clock.
func step(max_iterations: int = 64, max_milliseconds: int = 2) -> Dictionary:
	if _pending_cancel:
		_pending_cancel = false
		return _report("cancelled", true, null, error)
	if not _running:
		return {"done": true, "status": "idle", "iterations": 0, "elapsed_ms": 0, "layout": null}
	if _advancing:
		return _report("running", false, null, "Cannot step from a generation callback.")
	if max_iterations < 1 or max_iterations > 0x7fffffff or max_milliseconds < 0 or max_milliseconds > 0x7fffffff:
		return _report("invalid_budget", false, null, "Expected 1..2147483647 iterations and 0..2147483647 milliseconds.")

	_advancing = true
	_remaining = max_iterations
	_slice_start = Time.get_ticks_usec()
	_deadline = _slice_start + max_milliseconds * 1000 if max_milliseconds else 0
	while not _stopped() and _remaining > 0 and (not _deadline or Time.get_ticks_usec() < _deadline):
		if not _controller:
			var problem := _setup()
			if not problem.is_empty():
				_stop("no_solution" if _data and _data.no_solution else "error", problem)
		elif _validation:
			_validate_next()
		elif _build:
			_convert_next()
		else:
			_advance()
	_active_usec += Time.get_ticks_usec() - _slice_start
	time_total = _active_usec / 1000
	_advancing = false
	var report := _report(_status, _status != "running", _result, error)
	if report.done:
		_release()
	return report

func _report(status: String, done: bool, layout: LayoutGrid2D = null, message := "") -> Dictionary:
	var report := {"done": done, "status": status, "iterations": iterations_count, "elapsed_ms": time_total, "layout": layout}
	if not message.is_empty():
		report.error = message
	return report

func _release() -> void:
	_path.clear()
	_validation = null
	_build = null
	_valid_snapshot = null
	_chains = []
	_controller = null
	_converter = null
	_data = null
	_result = null
	_running = false

func _elapsed_usec() -> int:
	return _active_usec + (Time.get_ticks_usec() - _slice_start if _advancing else 0)

func _stop(status: String, message: String) -> void:
	_status = status
	error = message

func _stopped() -> bool:
	if _status != "running":
		return true
	if _controller and not _controller.error.is_empty():
		_stop("error", _controller.error)
	elif _data and _data.spaces and not _data.spaces.error.is_empty():
		_stop("error", _data.spaces.error)
	elif _token.is_valid() and _token.call():
		_token = Callable()
		_stop("cancelled", "Cancelled.")
	elif configuration.early_stop_if_iterations_exceeded >= 0 and iterations_count > configuration.early_stop_if_iterations_exceeded:
		_stop("iteration_limit", "Iteration limit exceeded.")
	elif configuration.early_stop_if_time_exceeded >= 0 and _elapsed_usec() >= configuration.early_stop_if_time_exceeded * 1000:
		_stop("time_limit", "Time limit exceeded.")
	return _status != "running"

func _advance() -> void:
	if _path.is_empty():
		_push(_data.fixed)
	var frame := _path.back() as _ChainSearch
	match frame.advance():
		_ChainSearch.Result.FOUND:
			if _stopped():
				return
			if _path.size() == _chains.size():
				_finish(frame.result)
			else:
				_push(frame.result)
		_ChainSearch.Result.EXHAUSTED:
			_path.pop_back()

func _push(initial: Dictionary) -> void:
	var frame := _ChainSearch.new(initial, _chains[_path.size()], _controller, configuration, _rng)
	frame.perturbed.connect(_perturbed)
	frame.partial_valid.connect(_partial)
	frame.annealed.connect(_event)
	_path.append(frame)

func _finish(layout: Dictionary) -> void:
	_validation = _controller._start_scan(layout)
	_path.clear()

func _validate_next() -> void:
	if not _controller._scan_row(_validation):
		return
	var layout := _validation.layout
	var fixed := is_same(layout, _data.fixed)
	var valid := _validation.energy == 0
	_validation = null
	if fixed and not valid:
		_stop("no_solution", "Fixed rooms violate placement constraints.")
		return
	if fixed and not _chains.is_empty():
		return
	if not valid or layout.size() != _data.graph.vertices_count:
		_stop("no_solution", "Invalid final layout.")
		return
	_data.spaces._release_corridors()
	_build_rng_state = _rng.state
	_build = _converter._begin(layout)

func _convert_next() -> void:
	if not _converter._advance(_build):
		return
	if not _build.result:
		_stop("no_solution", _converter.error)
		return
	if not _valid_snapshot and on_valid.has_connections():
		# Rebuild with the same draws, one room or door per step. The observer
		# owns its copy and cannot see a result that is later cancelled mid-build.
		_valid_snapshot = _build.result
		_rng.state = _build_rng_state
		_build = _converter._begin(_build.layout)
		return
	if _valid_snapshot:
		on_valid.emit(_valid_snapshot)
		if _status != "running":
			return
	_result = _build.result
	_status = "success"

## Observers receive independent objects without advancing the search RNG.
func _snapshot(layout: Dictionary, doors: bool) -> LayoutGrid2D:
	var state := _rng.state
	var snapshot := _converter.convert(layout, doors)
	_rng.state = state
	if not snapshot:
		_stop("error", _converter.error)
	return snapshot

func _perturbed(layout: Dictionary) -> void:
	_remaining -= 1
	iterations_count += 1
	if on_perturbed.has_connections():
		on_perturbed.emit(_snapshot(layout, false))

func _partial(layout: Dictionary) -> void:
	if on_partial_valid.has_connections():
		on_partial_valid.emit(_snapshot(layout, true))

func _event(kind: SimulatedAnnealingEventArgs.Type, chain: EdgarChain, iterations: int, previous: int, generated: int) -> void:
	if _status == "running" and on_simulated_annealing_event.has_connections():
		on_simulated_annealing_event.emit(SimulatedAnnealingEventArgs.new(kind, chain.number, iterations, previous, generated))

func _setup() -> String:
	if not _data:
		if _token.is_valid() and _early_stop_enabled():
			return "Cancellation and early stopping cannot be combined."
		if not configuration.simulated_annealing_configuration or configuration.simulated_annealing_max_branching < 1:
			return "Invalid annealing settings."
		_data = LevelGeometryData.new(_level, true)
		return _data.error
	if not _data.prepare_next():
		return ""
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
	_validation = _controller._start_scan(_data.fixed)
	return _data.spaces.error

func _make_chains() -> Array[EdgarChain]:
	return _data.get_chains(configuration)
