extends RefCounted

const SimulatedAnnealingConfiguration := preload("simulated_annealing_configuration.gd")

var cycles: int
var trials_per_cycle: int
var max_iterations_without_success: int
var max_stage_two_failures: int
var handle_trees_greedily := true

func _init(cycle_count: int = 50, trials: int = 100, max_iterations: int = 100, max_failures: int = 10000) -> void:
	cycles = cycle_count
	trials_per_cycle = trials
	max_iterations_without_success = max_iterations
	max_stage_two_failures = max_failures

static func get_default_configuration() -> SimulatedAnnealingConfiguration:
	return SimulatedAnnealingConfiguration.new()

func smart_clone() -> SimulatedAnnealingConfiguration:
	var copy := SimulatedAnnealingConfiguration.new(cycles, trials_per_cycle, max_iterations_without_success, max_stage_two_failures)
	copy.handle_trees_greedily = handle_trees_greedily
	return copy
