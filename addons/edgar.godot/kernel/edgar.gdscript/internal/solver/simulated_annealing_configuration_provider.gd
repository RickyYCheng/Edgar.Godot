extends RefCounted

const SimulatedAnnealingConfiguration := preload("simulated_annealing_configuration.gd")
const SimulatedAnnealingConfigurationProvider := preload("simulated_annealing_configuration_provider.gd")

var _fixed: SimulatedAnnealingConfiguration
var _per_chain: Array[SimulatedAnnealingConfiguration] = []

func _init(settings: Variant = null) -> void:
	if settings == null:
		_fixed = SimulatedAnnealingConfiguration.new()
	elif settings is SimulatedAnnealingConfiguration:
		_fixed = settings
	elif settings is Array:
		_per_chain.assign(settings)

func get_configuration(number: int) -> SimulatedAnnealingConfiguration:
	if number < 0:
		return null
	if _fixed:
		return _fixed
	return _per_chain[number] if number < _per_chain.size() else null

func get_all_configurations() -> Array[SimulatedAnnealingConfiguration]:
	if _fixed:
		return [_fixed]
	return _per_chain.duplicate()

func smart_clone() -> SimulatedAnnealingConfigurationProvider:
	if _fixed:
		return SimulatedAnnealingConfigurationProvider.new(_fixed.smart_clone())
	var copies: Array[SimulatedAnnealingConfiguration] = []
	for settings in _per_chain:
		copies.append(settings.smart_clone())
	return SimulatedAnnealingConfigurationProvider.new(copies)
