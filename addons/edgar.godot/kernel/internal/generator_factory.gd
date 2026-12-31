# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@abstract
extends RefCounted

const _METHODS := {
	&"cons": 6,
	&"inject_seed": 1,
	&"generate_layout": 0,
	&"generate_layout_with_seed_injection": 1,
}


static func from_script(path: String) -> Callable:
	if not ResourceLoader.exists(path, "Script"):
		return Callable()
	var script := ResourceLoader.load(path, "Script") as Script
	if not script or not script.can_instantiate() \
			or not ClassDB.is_parent_class(script.get_instance_base_type(), &"RefCounted") \
			or not _has_contract(script.get_script_method_list()):
		return Callable()
	if script is GDScript and script.has_method(&"is_available") and not script.call(&"is_available"):
		return Callable()
	# Keep the optional script alive until its static factory has returned.
	return func(nodes, edges, layers, distance, default_mode, override_mode):
		return script.call(&"cons", nodes, edges, layers, distance, default_mode, override_mode)


static func from_native(generator: StringName) -> Callable:
	if not ClassDB.class_exists(generator) or not ClassDB.is_parent_class(generator, &"RefCounted") \
			or not _has_contract(ClassDB.class_get_method_list(generator, true), generator):
		return Callable()
	return func(nodes, edges, layers, distance, default_mode, override_mode):
		return ClassDB.class_call_static(generator, &"cons", nodes, edges, layers, distance, default_mode, override_mode)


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
