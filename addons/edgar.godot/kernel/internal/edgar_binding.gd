# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

const ID := &"gdscript"
const _METHODS := {
	&"cons": 6,
	&"inject_seed": 1,
	&"generate_layout": 0,
	&"generate_layout_with_seed_injection": 1,
}


static func factory() -> Callable:
	return _script_factory("res://addons/edgar.godot/kernel/internal/edgar_gdscript_generator.gd")


static func _script(path: String) -> Script:
	if not ResourceLoader.exists(path, "Script"):
		return null
	var script := ResourceLoader.load(path, "Script") as Script
	if script == null or not script.can_instantiate():
		return null
	return script


static func _script_factory(path: String) -> Callable:
	var script := _script(path)
	if script != null and ClassDB.is_parent_class(script.get_instance_base_type(), &"RefCounted") \
			and _has_contract(script.get_script_method_list()):
		if script is GDScript and script.has_method(&"is_available") and not script.call(&"is_available"):
			return Callable()
		# Keep the optional script alive until its static factory has returned.
		return func(nodes, edges, layers, distance, default_mode, override_mode):
			return script.call(&"cons", nodes, edges, layers, distance, default_mode, override_mode)
	return Callable()


static func _has_contract(methods: Array[Dictionary], native_class: StringName = &"") -> bool:
	var required := _METHODS.duplicate()
	for method in methods:
		var key: StringName = method.name
		if not required.has(key):
			continue
		# ClassDB may return names only in a release export.
		if native_class != &"" and not method.has("args"):
			if ClassDB.class_get_method_argument_count(native_class, key) != required[key]:
				return false
		elif method.args.size() != required[key] or bool(method.flags & METHOD_FLAG_STATIC) != (key == &"cons"):
			return false
		required.erase(key)
	return required.is_empty()
