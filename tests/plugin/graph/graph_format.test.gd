# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const GraphFile := preload("res://addons/edgar.godot/graph/internal/graph_file.gd")
const Upgrade := preload("res://addons/edgar.godot/editor/internal/migrate_graphs.gd")
const VAULT := preload("res://examples/shared/dungeon/vault.edgar-graph")
const ROOM := "res://examples/scene_rooms/shaft.tscn"
const OTHER_ROOM := "res://examples/scene_rooms/gallery.tscn"

var _path: String


func before_case(_case_def: VestDefs.Case) -> void:
	_path = "res://.format-%d-%d.edgar-graph" % [OS.get_process_id(), Time.get_ticks_usec()]


func after_case(_case_def: VestDefs.Case) -> void:
	for file in [_path, _path + ".uid", _path + ".import"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


func _source() -> Dictionary:
	return {
		"nodes": {
			"B": {"edgar_layer": 0, "is_corridor_room": false, "position_offset": {"x": 0.25, "y": -8}},
			"A": {"edgar_layer": 0, "is_corridor_room": false, "offset": "custom"},
		},
		"edges": [{"from_node": "A", "to_node": "B", "notes": ["one", null]}],
		"layers": [[ROOM]], "custom": {"path": ROOM},
		"room_template_repeat_mode_default": null, "room_template_repeat_mode_override": null,
	}


func test_load_preload_and_uid_use_the_same_graph_without_an_import_cache() -> void:
	expect(VAULT is EdgarGraphResource)
	expect(VAULT == load(VAULT.resource_path))
	expect(VAULT == load("uid://dss86uil7won2"))
	expect_not(FileAccess.file_exists(VAULT.resource_path + ".import"))
	expect("edgar-graph" in ResourceLoader.get_recognized_extensions_for_type("EdgarGraphResource"))
	expect("edgar-graph" in ResourceSaver.get_recognized_extensions(VAULT))
	expect_not("edgar-graph" in ResourceSaver.get_recognized_extensions(Resource.new()))
	expect_not("edgar-graph" in ResourceLoader.get_recognized_extensions_for_type("Texture2D"))
	expect_equal(ResourceLoader.get_resource_uid(VAULT.resource_path), ResourceUID.text_to_id("uid://dss86uil7won2"))


func test_round_trip_keeps_order_extensions_and_settings_without_sharing_data() -> void:
	var source := _source()
	var graph := EdgarGraphResource.from_dictionary(source)
	expect(graph != null)
	if graph == null:
		return
	source.nodes.clear()
	expect_equal(graph.nodes.keys(), ["B", "A"])
	expect_equal(graph.layer_names.size(), 1)
	expect_equal(graph.room_template_repeat_mode_default, 2)
	expect_equal(graph.room_template_repeat_mode_override, -1)
	graph.minimum_room_distance = 5
	graph.room_template_repeat_mode_default = 0
	expect_equal(ResourceSaver.save(graph, _path), OK)
	var fresh := ResourceLoader.load(_path, "EdgarGraphResource") as EdgarGraphResource
	expect(fresh != null)
	if not fresh:
		return
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_path))
	expect_equal(disk.nodes.keys(), ["B", "A"])
	expect_equal(disk.edges[0].notes, ["one", null])
	expect_equal(disk.custom.path, ROOM)
	expect_equal(fresh.minimum_room_distance, 5)
	expect_equal(fresh.room_template_repeat_mode_default, 0)
	expect_equal(fresh.nodes.A.offset, "custom")
	expect_equal(fresh.nodes.B.position_offset.x, 0.25)
	var changed := []
	fresh.changed.connect(func(): changed.append(true))
	fresh.minimum_room_distance = 8
	expect_equal(ResourceSaver.save(fresh), OK)
	expect_equal(changed.size(), 1)
	expect_equal(GraphFile.read(_path).minimum_room_distance, 8.0)


func test_cache_ignore_and_replace_refresh_the_expected_instances() -> void:
	var graph := EdgarGraphResource.from_dictionary(_source())
	expect_equal(ResourceSaver.save(graph, _path), OK)
	var cached := load(_path) as EdgarGraphResource
	var changes := []
	cached.changed.connect(func(): changes.append(true))
	graph.nodes.A.offset = "new"
	graph.minimum_room_distance = 17
	expect_equal(ResourceSaver.save(graph, _path), OK)
	expect(load(_path) == cached)
	expect_equal(cached.nodes.A.offset, "custom")
	var fresh := ResourceLoader.load(_path, "", ResourceLoader.CACHE_MODE_IGNORE) as EdgarGraphResource
	expect(fresh != cached)
	expect_equal(fresh.minimum_room_distance, 17)
	expect_empty(changes)
	expect_equal(cached.minimum_room_distance, 0)
	var updated := ResourceLoader.load(_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	expect(updated == cached)
	expect_equal(cached.nodes.A.offset, "new")
	expect_equal(cached.minimum_room_distance, 17)
	expect_equal(changes.size(), 1)


func test_invalid_save_and_replace_do_not_destroy_an_existing_graph() -> void:
	var graph := EdgarGraphResource.from_dictionary(_source())
	expect_equal(ResourceSaver.save(graph, _path), OK)
	var original := FileAccess.get_file_as_string(_path)
	var changed := []
	graph.changed.connect(func(): changed.append(true))
	expect_not(graph.replace_data({"nodes": {}, "edges": 1, "layers": []}))
	expect_empty(changed)
	expect_equal(graph.nodes.size(), 2)
	for bad in [Vector2.ZERO, INF, NAN, Resource.new(), {3: false}]:
		graph.nodes.A.bad = bad
		expect_equal(ResourceSaver.save(graph, _path), ERR_INVALID_DATA)
		expect_equal(FileAccess.get_file_as_string(_path), original)
	var loop := []
	loop.append(loop)
	graph.nodes.A.bad = loop
	expect_equal(ResourceSaver.save(graph, _path), ERR_INVALID_DATA)
	loop.clear()
	graph.nodes.A.erase("bad")
	graph.edges[0].to_node = "missing"
	expect_equal(ResourceSaver.save(graph, _path), ERR_INVALID_DATA)
	expect_equal(FileAccess.get_file_as_string(_path), original)


func test_type_queries_only_claim_project_graphs_during_script_discovery() -> void:
	var loader := EdgarGraphFormatLoader.new()
	for path in ["res://graph_document.gd", "res://room.edgar-graph.gd", "res://Generator.cs",
			"res://edgar.gdextension", "user://room.edgar-graph", "res://../room.edgar-graph"]:
		expect_not(loader._recognize_path(path, &""), path)
		expect_equal(loader._get_resource_type(path), "")
		expect_equal(loader._get_resource_script_class(path), "")
	expect(loader._recognize_path(_path, &"EdgarGraphResource"))
	expect_not(loader._recognize_path(_path, &"PackedScene"))
	expect_equal(loader._get_resource_type(_path), "Resource")
	expect_equal(loader._get_resource_script_class(_path), "EdgarGraphResource")


func test_format_boundary_rejects_external_paths_script_references_and_nested_corruption() -> void:
	var loader := EdgarGraphFormatLoader.new()
	var saver := EdgarGraphFormatSaver.new()
	var graph := EdgarGraphResource.new()
	for path in ["user://file.edgar-graph", "res://../file.edgar-graph", "res://a/../file.edgar-graph",
			"res://file.json", "res://file.edgar-graph::sub", "file.edgar-graph"]:
		expect_not(loader._recognize_path(path, &"Resource"), path)
		expect_not(saver._recognize_path(graph, path), path)
	expect_equal(loader._load(_path, "user://file.edgar-graph", false, 0), ERR_UNAUTHORIZED)
	var script_uid := ResourceUID.path_to_uid(EdgarGraphResource.resource_path)
	expect(script_uid.begins_with("uid://"))
	for template in [script_uid, "res://x.GD", "user://outside.tmj", "res://../foreign.tscn", "res://x.gd", "res://x.cs",
			"res://nested.edgar-graph", "res://a\\..\\x.tmj", "uid://", "http://remote.tmj"]:
		expect_not(GraphFile.is_valid(_source().merged({"layers": [[template]]}, true)), template)
	for data in [{"nodes": {}}, {"edges": [null]}, {"layer_names": [null]}, {"layers": [[42]]},
			{"minimum_room_distance": 2147483648}, {"minimum_room_distance": 1.5}]:
		expect_not(GraphFile.is_valid(_source().merged(data, true)))


func test_dependencies_and_renames_only_touch_matching_template_references() -> void:
	var graph := EdgarGraphResource.from_dictionary(_source())
	var uid := "uid://q6u42qledcbl"
	graph.layers = [[ROOM], [ROOM], [OTHER_ROOM], [uid], ["res://examples/shared/basic.tmj"]]
	expect_equal(ResourceSaver.save(graph, _path), OK)
	var deps := ResourceLoader.get_dependencies(_path)
	expect_equal(deps.size(), 4)
	expect(deps.has(OTHER_ROOM))
	expect(deps.has(uid))
	expect(Array(deps).any(func(d: String): return d.ends_with("::::" + ROOM)))
	expect(Array(deps).any(func(d: String): return d.ends_with("::::" + EdgarGraphResource.resource_path)))
	var loader := EdgarGraphFormatLoader.new()
	deps = loader._get_dependencies(_path, true)
	expect_equal(deps.size(), 4)
	expect(deps.has(OTHER_ROOM + "::PackedScene"))
	expect(deps.has(uid + "::PackedScene"))
	expect(Array(deps).any(func(d: String): return d.ends_with("::PackedScene::" + ROOM)))
	expect(Array(deps).any(func(d: String): return d.ends_with("::Script::" + EdgarGraphResource.resource_path)))
	var source := FileAccess.get_file_as_string(_path)
	expect_equal(loader._rename_dependencies(_path, {ROOM: "user://a.tscn"}), ERR_INVALID_DATA)
	expect_equal(FileAccess.get_file_as_string(_path), source)
	expect_equal(loader._rename_dependencies(_path, {ROOM: OTHER_ROOM, uid: ROOM}), OK)
	var saved := GraphFile.read(_path)
	expect_equal(saved.layers, [[OTHER_ROOM], [OTHER_ROOM], [OTHER_ROOM], [uid], ["res://examples/shared/basic.tmj"]])
	expect_equal(saved.custom.path, ROOM)


func test_draft_defaults_and_kernel_markers_do_not_treat_false_as_a_graph() -> void:
	var source := _source()
	var names: Array[int] = []
	source.layer_names = names
	var graph := EdgarGraphResource.from_dictionary(source)
	expect_equal(graph.layer_names.size(), 1)
	expect(graph.layer_names[0] is String)
	expect_empty(names)
	var unrelated := Resource.new()
	for value in [false, 0, "true", 2]:
		unrelated.set_meta("is_edgar_graph", value)
		expect_not(EdgarGodotGenerator.resource_valid(unrelated))
	expect(EdgarGodotGenerator.resource_valid(graph))


func _old_sidecar(uid: String, source: String, importer := "Edgar Graph Importer") -> void:
	var config := ConfigFile.new()
	config.set_value("remap", "uid", uid)
	config.set_value("remap", "importer", importer)
	config.set_value("deps", "source_file", source)
	expect_equal(config.save(_path + ".import"), OK)


func test_upgrade_preserves_json_and_can_finish_an_interrupted_sidecar_change() -> void:
	var uid := ResourceUID.id_to_text(ResourceUID.create_id())
	expect_equal(GraphFile.write(_path, _source()), OK)
	var text := FileAccess.get_file_as_string(_path)
	for attempt in 2:
		_old_sidecar(uid, _path)
		expect_equal(Upgrade._upgrade(_path), OK)
		expect_equal(FileAccess.get_file_as_string(_path + ".uid").strip_edges(), uid)
		expect_equal(FileAccess.get_file_as_string(_path), text)
		expect_false(FileAccess.file_exists(_path + ".import"))


func test_upgrade_never_replaces_an_unrelated_sidecar_or_reassigns_a_uid() -> void:
	var uid := ResourceUID.id_to_text(ResourceUID.create_id())
	expect_equal(GraphFile.write(_path, _source()), OK)
	_old_sidecar(uid, _path, "Other Importer")
	expect_equal(Upgrade._upgrade(_path), ERR_FILE_UNRECOGNIZED)
	_old_sidecar(uid, VAULT.resource_path)
	expect_equal(Upgrade._upgrade(_path), ERR_FILE_UNRECOGNIZED)
	_old_sidecar(ResourceUID.path_to_uid(VAULT.resource_path), _path)
	expect_equal(Upgrade._upgrade(_path), ERR_ALREADY_IN_USE)
	expect_false(FileAccess.file_exists(_path + ".uid"))
	_old_sidecar(uid, _path)
	var old := FileAccess.get_file_as_string(_path + ".import")
	var file := FileAccess.open(_path + ".uid", FileAccess.WRITE)
	var other := ResourceUID.id_to_text(ResourceUID.create_id())
	file.store_line(other)
	file.close()
	expect_equal(Upgrade._upgrade(_path), ERR_ALREADY_EXISTS)
	expect_equal(FileAccess.get_file_as_string(_path + ".uid").strip_edges(), other)
	expect_equal(FileAccess.get_file_as_string(_path + ".import"), old)
