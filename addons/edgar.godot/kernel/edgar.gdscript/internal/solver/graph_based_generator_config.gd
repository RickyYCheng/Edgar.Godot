extends RefCounted

const _ChainDecompositionConfig := preload("chain_decomposition_config.gd")
const _EdgarChain := preload("chain.gd")
const _GraphBasedGeneratorConfig := preload("graph_based_generator_config.gd")
const _SimulatedAnnealingConfigProvider := preload("simulated_annealing_config_provider.gd")

var early_stop_if_iterations_exceeded := -1
var early_stop_if_time_exceeded := -1
var throw_if_repeat_mode_not_satisfied := false
var chain_decomposition_config := _ChainDecompositionConfig.new()
var chains: Array[_EdgarChain] = []
var annealing_config_provider := _SimulatedAnnealingConfigProvider.new()
var simulated_annealing_max_branching := 5
var optimize_corridor_constraints := false

func smart_clone() -> _GraphBasedGeneratorConfig:
	var copy := _GraphBasedGeneratorConfig.new()
	copy.early_stop_if_iterations_exceeded = early_stop_if_iterations_exceeded
	copy.early_stop_if_time_exceeded = early_stop_if_time_exceeded
	copy.throw_if_repeat_mode_not_satisfied = throw_if_repeat_mode_not_satisfied
	copy.chain_decomposition_config = chain_decomposition_config.smart_clone()
	for chain in chains:
		copy.chains.append(_EdgarChain.new(chain.nodes, chain.number, chain.is_from_face))
	copy.annealing_config_provider = annealing_config_provider.smart_clone()
	copy.simulated_annealing_max_branching = simulated_annealing_max_branching
	copy.optimize_corridor_constraints = optimize_corridor_constraints
	return copy
