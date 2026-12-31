# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGodot
extends RefCounted

const _PROXY_SETTING := "Edgar/kernel/edgar_kernel_proxy"
const _DEFAULT_PROXY := "res://addons/edgar.godot/proxy/yati/edgar_yati_proxy.gd"
const Binding := preload("internal/edgar_binding.gd")
const _METHODS := {
	&"cons": 6,
	&"inject_seed": 1,
	&"generate_layout": 0,
	&"generate_layout_with_seed_injection": 1,
}


static func get_proxy() -> GDScript:
	var path: Variant = ProjectSettings.get_setting(_PROXY_SETTING, _DEFAULT_PROXY)
	if not path is String:
		return null
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if not ResourceUID.has_id(id):
			return null
		path = ResourceUID.get_id_path(id)
	if not path.begins_with("res://") or path.contains("..") or not path.ends_with(".gd") or not ResourceLoader.exists(path):
		return null
	var proxy := ResourceLoader.load(path) as GDScript
	if proxy == null:
		return null
	var required := [&"get_lnk", &"get_anchor", &"load_room"]
	for method in proxy.get_script_method_list():
		if method.flags & METHOD_FLAG_STATIC and method.args.size() >= 1 \
				and method.args.size() - method.default_args.size() <= 1:
			required.erase(StringName(method.name))
	if not required.is_empty():
		push_error("Edgar: proxy is missing static methods: %s." % [required])
		return null
	return proxy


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
