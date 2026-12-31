# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const Metadata := preload("res://addons/edgar.godot/templates/2d/internal/yati/template_metadata.gd")
const Proxy := preload("res://addons/edgar.godot/templates/2d/internal/yati/edgar_yati_proxy.gd")
const Processor := preload("res://addons/edgar.godot/templates/2d/internal/yati/post_processor.gd")
const Scenes := preload("res://addons/edgar.godot/templates/2d/internal/scene_template.gd")
const CHOIR := "res://examples/physics_streaming/choir.tmj"
const MINE := "res://examples/scene_rooms/shaft.tscn"


func test_tiled_metadata_matches_instantiated_rooms() -> void:
	for path in [CHOIR, "res://examples/shared/basic.tmj", "res://examples/shared/limit.tmj"]:
		var metadata := Metadata.parse(path)
		var room := Proxy.load_room(path)
		expect_equal(metadata.lnk, room.get_meta("lnk"))
		expect_equal(metadata.anchor, room.get_meta("anchor"))
		expect_equal(metadata.tile_size, room.get_meta("tile_size"))
		expect_not(room.has_node("lnk"))
		room.free()


func test_each_destination_receives_independent_tiles_and_metadata_from_the_batch() -> void:
	var cache := {}
	for path in [CHOIR, MINE]:
		var first := Proxy.load_room_cached(path, cache)
		first.queue_free()
		var second := Proxy.load_room_cached(path, cache)
		second.queue_free()
		expect_not_equal(first, second)
		var layer_a := first.get_node("col") as TileMapLayer
		var layer_b := second.get_node("col") as TileMapLayer
		expect_equal(layer_a.tile_map_data, layer_b.tile_map_data)
		layer_a.clear()
		expect_not(layer_b.get_used_cells().is_empty())
		var link_a: Dictionary = first.get_meta("lnk")
		var link_b: Dictionary = second.get_meta("lnk")
		expect_equal(link_a, link_b)
		expect_not(is_same(link_a, link_b))
		expect_not(is_same(link_a.doors, link_b.doors))
	expect_equal(cache.size(), 2)


func test_scene_inheritance_keeps_the_base_geometry_and_local_pivot() -> void:
	var path := "res://tests/plugin/templates/fixtures/inherited_shaft.tscn"
	var parent := Scenes.get_lnk(MINE)
	var link := Proxy.get_lnk(path)
	expect_equal(link, parent)
	expect_equal(Proxy.get_anchor(path), Vector2(4, 5))
	expect_not_equal(Scenes.get_anchor(MINE), Vector2(4, 5))
	if not link.is_empty():
		link.doors.clear()
		expect_equal(Proxy.get_lnk(path).doors.size(), 2)
		expect_equal(Scenes.get_lnk(MINE).doors.size(), 2)
	var instance := Proxy.load_room(path)
	expect_equal(instance.get_meta("lnk"), parent)
	expect_equal(instance.get_meta("anchor"), Vector2(4, 5))
	instance.free()


func test_scene_uid_and_path_have_the_same_link_and_anchor() -> void:
	var uid := ResourceUID.id_to_text(ResourceLoader.get_resource_uid(MINE))
	expect_not(Scenes.get_lnk(MINE).is_empty())
	expect_equal(Proxy.get_lnk(uid), Scenes.get_lnk(MINE))
	expect_equal(Proxy.get_anchor(uid), Scenes.get_anchor(MINE))
	var room := Proxy.load_room(uid)
	expect(room != null)
	if room:
		room.free()
	for missing in ["res://missing.tscn", "res://missing.tmj", "res://missing.tmx", "res://icon.svg"]:
		expect_empty(Proxy.get_lnk(missing))
		expect_equal(Proxy.get_anchor(missing), Vector2.ZERO)
		expect_equal(Proxy.load_room(missing), null)


func test_incomplete_tiled_sources_do_not_produce_links() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CHOIR))
	var group: Dictionary = data.layers.filter(func(layer): return layer.name == "lnk")[0]
	expect_not(Metadata.from_map(data).is_empty())
	var width: float = data.tilewidth
	data.tilewidth = 0
	expect_empty(Metadata.from_map(data))
	data.tilewidth = width
	var boundary: Dictionary = group.objects.filter(func(o): return o.name == "Boundary")[0]
	boundary.polygon[0].erase("x")
	expect_empty(Metadata.from_map(data))
	group.objects.erase(boundary)
	expect_empty(Metadata.from_map(data))
	group.objects = null
	expect_empty(Metadata.from_map(data))
	data.layers = []
	expect_empty(Metadata.from_map(data))
	for bad in ["[0, 8]", "[-1]", "[1.5]", "[true]", "null", "false", "[]"]:
		expect_empty(Processor.parse_transformations(bad))


func test_invalid_tiled_field_types_fail_without_script_errors() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CHOIR))
	var group: Dictionary = data.layers.filter(func(layer): return layer.name == "lnk")[0]
	var boundary: Dictionary = group.objects.filter(func(o): return o.name == "Boundary")[0]
	var orientation: Variant = data.get("orientation")
	data.orientation = 0
	expect_empty(Metadata.from_map(data))
	data.orientation = orientation
	group.name = []
	expect_empty(Metadata.from_map(data))
	group.name = "lnk"
	boundary.name = false
	expect_empty(Metadata.from_map(data))
	boundary.name = "Boundary"
	group.properties = [{"name": 1, "value": "ignored"}]
	expect_not(Metadata.from_map(data).is_empty())


func test_incomplete_import_nodes_are_left_for_the_renderer_to_report() -> void:
	var base := Node2D.new()
	var layer := TileMapLayer.new()
	base.add_child(layer)
	var processor := Processor.new()
	expect_equal(processor._post_process(base), base)
	var link := Node2D.new()
	link.name = "lnk"
	base.add_child(link)
	expect_equal(processor._post_process(base), base)
	var boundary := Node2D.new()
	boundary.set_meta("lnk", false)
	link.add_child(boundary)
	expect_equal(processor._post_process(base), base)
	boundary.remove_meta("lnk")
	boundary.name = "Boundary"
	expect_equal(processor._post_process(base), base)
	expect_not(base.has_meta("lnk"))
	expect(base.has_node("lnk"))
	base.free()
