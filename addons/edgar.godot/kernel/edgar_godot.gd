# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGodot
extends RefCounted

const PROXY_SETTING := "Edgar/kernel/edgar_kernel_proxy"
const DEFAULT_PROXY := "res://addons/edgar.godot/templates/2d/internal/yati/edgar_yati_proxy.gd"
const Binding := preload("internal/edgar_binding.gd")


static func get_proxy() -> GDScript:
	var path: Variant = ProjectSettings.get_setting(PROXY_SETTING, DEFAULT_PROXY)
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
