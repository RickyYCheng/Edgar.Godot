extends SceneTree
## Run from an isolated host copy with the real addon, graph importer and scene assets.

const SCENE := "res://examples/scene_rooms/shaft.tscn"
const TILED := "res://examples/shared/basic.tmj"
var checks := 0
var failures := 0
var post_processed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var imported := load("res://examples/shared/level.edgar-graph") as EdgarGraphResource
	_check(EdgarGodotGenerator.resource_valid(imported), "plugin imported .edgar-graph")
	if imported:
		# Keep the same two-room graph while switching from Tiled to scene templates.
		var level := imported.duplicate(true) as EdgarGraphResource
		level.set_meta("nodes", {
			"A": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "is_pivot": false},
			"B": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "is_pivot": true},
		})
		level.set_meta("edges", [{"from_node": "A", "to_node": "B"}])
		level.set_meta("layers", [[TILED]])
		var gen := EdgarGodotGenerator.from_resource(level, &"gdscript")
		_check(gen != null and gen.get_backend() == &"gdscript", "explicit Tiled graph backend")
		var result := gen.generate_layout_with_seed_injection(42) if gen else {}
		_check(result.get("rooms", []).size() == 2 and result.rooms[0].template == TILED,
				"Tiled proxy and real GD kernel")
		level.set_meta("layers", [[SCENE]])
		_renderer(level)
	await process_frame
	print("GDScript host: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _renderer(level: EdgarGraphResource) -> void:
	var renderer := EdgarRenderer2D.new()
	root.add_child(renderer)
	var tiles := TileMapLayer.new()
	tiles.name = "col"
	tiles.tile_set = load("res://examples/shared/old_tile_set.tres")
	renderer.add_child(tiles)
	renderer.tile_map_layers.append(tiles)
	renderer.post_process.connect(func(_r, layer, name):
		if layer == tiles and name == "col":
			post_processed += 1)
	renderer.seed = 42
	renderer.level = level
	_check(renderer.generator != null and renderer.generator.get_backend() == &"gdscript", "Renderer binding")
	renderer.anchor_offset = Vector2.INF
	var layout := renderer.generate_layout()
	_check(is_same(layout, renderer.layout), "Renderer returns the accepted layout")
	_check(layout.get("rooms", []).size() == 2, "Renderer received two rooms")
	if not layout.is_empty():
		for room in layout.rooms:
			_check(room.template == SCENE and room.edgar_layer == 0 and room.is_pivot == (room.room == "B")
					and room.doors.size() == 1, "scene template, adjacency and room metadata")
		_check(renderer.anchor_offset.is_finite(), "pivot anchor calculated")
		_check(renderer.render(), "explicit painting succeeded")
		var cells := tiles.get_used_cells()
		_check(not cells.is_empty() and post_processed == 1, "tile data and post-process signal")
		print("Headless scene: %d rooms, %d used cells, anchor %s" % [
				layout.rooms.size(), cells.size(), renderer.anchor_offset])
		renderer.seed = 42
		renderer.generate_layout()
		_check(renderer.layout == layout, "Renderer seed replay")
	renderer.queue_free()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
