extends RefCounted

const ChainDecompositionConfiguration := preload("chain_decomposition_configuration.gd")
const EdgarChain := preload("chain.gd")
const GraphBasedGeneratorConfiguration := preload("graph_based_generator_configuration.gd")
const SimulatedAnnealingConfigurationProvider := preload("simulated_annealing_configuration_provider.gd")

var early_stop_if_iterations_exceeded := -1
var early_stop_if_time_exceeded := -1
var throw_if_repeat_mode_not_satisfied := false
var chain_decomposition_configuration := ChainDecompositionConfiguration.new()
var chains: Array[EdgarChain] = []
var simulated_annealing_configuration := SimulatedAnnealingConfigurationProvider.new()
var simulated_annealing_max_branching := 5
var optimize_corridor_constraints := false

func smart_clone() -> GraphBasedGeneratorConfiguration:
	var copy := GraphBasedGeneratorConfiguration.new()
	copy.early_stop_if_iterations_exceeded = early_stop_if_iterations_exceeded
	copy.early_stop_if_time_exceeded = early_stop_if_time_exceeded
	copy.throw_if_repeat_mode_not_satisfied = throw_if_repeat_mode_not_satisfied
	copy.chain_decomposition_configuration = chain_decomposition_configuration.smart_clone()
	for chain in chains:
		copy.chains.append(EdgarChain.new(chain.nodes, chain.number, chain.is_from_face))
	copy.simulated_annealing_configuration = simulated_annealing_configuration.smart_clone()
	copy.simulated_annealing_max_branching = simulated_annealing_max_branching
	copy.optimize_corridor_constraints = optimize_corridor_constraints
	return copy
