@tool
extends SceneTree
## A single installed kernel and The Old Mine's saved scene.
## Run as --script or as verify.gd in the editor contract plugin.

const EXAMPLE := "res://examples/scene_rooms/the_old_mine.tscn"
static var checks := 0
static var failures := 0


func _initialize() -> void:
	quit(0 if check() else 1)


static func check() -> bool:
	checks = 0
	failures = 0
	var id := EdgarGodot.Binding.ID
	var scene := (load(EXAMPLE) as PackedScene).instantiate()
	var renderer := scene.get_node("EdgarRenderer2D") as EdgarRenderer2D
	_expect(_bound(renderer, id), "scene uses installed kernel")
	_expect(renderer.layout.get("rooms", []).size() == 2, "saved layout intact")
	var level := renderer.level.duplicate(true) as EdgarGraphResource
	scene.free()
	_exercise(EdgarRenderer2D.new(), level, id)
	_exercise(EdgarLoadableRenderer2D.new(), level, id)
	_recovery(level, id)
	print("Renderer backend: editor_hint=", Engine.is_editor_hint(), " installed=", id,
			" checks=", checks, " failures=", failures)
	return failures == 0


static func _bound(renderer: EdgarRenderer2D, id: StringName) -> bool:
	return renderer.generator != null and renderer.generator.get_backend() == id


static func _exercise(renderer: EdgarRenderer2D, level: EdgarGraphResource, id: StringName) -> void:
	renderer.name = "Renderer"
	_expect(not renderer.get_property_list().any(func(p): return p.name == &"backend"), "no backend property")
	renderer.seed = 123
	renderer.level = level
	_expect(_bound(renderer, id), "initial binding " + id)
	var button: Callable = renderer.get("_generate_layout_btn")
	_expect(button.is_valid() and button.get_method() == &"generate_layout", "inspector generation button")
	var original := renderer.generator
	var generated: Variant = button.call()
	_expect(is_same(generated, renderer.layout), "inspector returns accepted layout " + id)
	var first := renderer.layout.duplicate(true)
	_expect(first.get("rooms", []).size() == 2, "real generation " + id)
	var direct := EdgarGodotGenerator.from_resource(level, id)
	if direct:
		var expected := direct.generate_layout_with_seed_injection(123)
		for room in expected.get("rooms", []):
			var metadata: Dictionary = level.get_meta("nodes")[room.room]
			room.edgar_layer = metadata.edgar_layer
			room.is_pivot = metadata.is_pivot
		_expect(not expected.is_empty() and first == expected, "seed forwarded " + id)
	else:
		_expect(false, "reference generation " + id)
	renderer.seed = 42
	renderer.generate_layout()
	_expect(renderer.generator == original, "seed changes keep generator")
	renderer.seed = 123
	var previous := renderer.layout
	level.emit_changed()
	_expect(renderer.generator != original and _bound(renderer, id), "resource change rebuilds " + id)
	button.call()
	_expect(not is_same(previous, renderer.layout) and renderer.layout == first, "seed replay after resource change")
	_round_trip(renderer, id, first)
	renderer.free()


static func _round_trip(renderer: EdgarRenderer2D, id: StringName, first: Dictionary) -> void:
	var packed := PackedScene.new()
	var path := "user://renderer_backend_%d.tscn" % Time.get_ticks_usec()
	if packed.pack(renderer) != OK or ResourceSaver.save(packed, path) != OK:
		_expect(false, "save renderer scene")
		return
	var saved := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var restored := saved.instantiate() as EdgarRenderer2D
	_expect(restored.get_script() == renderer.get_script() and restored.layout == first
			and restored.seed == 123 and _bound(restored, id), "scene round trip " + id)
	var saved_layout := restored.layout
	var replay := restored.generate_layout()
	_expect(is_same(replay, restored.layout) and not is_same(saved_layout, replay) and replay == first, "scene replay " + id)
	restored.free()


static func _recovery(level: EdgarGraphResource, id: StringName) -> void:
	var renderer := EdgarRenderer2D.new()
	renderer.level = level
	var old := renderer.generator
	var tiles := TileMapLayer.new()
	tiles.name = "col"
	tiles.tile_set = load("res://examples/shared/old_tile_set.tres")
	renderer.add_child(tiles)
	renderer.tile_map_layers.append(tiles)
	renderer.generate_layout()
	_expect(tiles.get_used_cells().is_empty(), "generation does not render")
	_expect(renderer.render(), "explicit render succeeded")
	var cells := tiles.get_used_cells()
	_expect(not cells.is_empty(), "explicit render populated tiles")
	var layout := renderer.layout.duplicate(true)
	var anchor := renderer.anchor_offset
	print("Expected rejection of graph without layers on assignment and generation")
	var broken := level.duplicate(true) as EdgarGraphResource
	broken.set_meta("layers", [])
	renderer.level = broken
	_expect(renderer.generate_layout().is_empty(), "failed request returns an empty result")
	_expect(renderer.generator == null and old != null and old.get_backend() == id, "no stale generator")
	_expect(not layout.is_empty() and renderer.layout == layout and renderer.anchor_offset == anchor
			and tiles.get_used_cells() == cells, "failed generation preserves layout, anchor and tiles")
	renderer.level = level
	var saved := renderer.layout
	renderer.generate_layout()
	_expect(_bound(renderer, id) and not is_same(saved, renderer.layout) and renderer.layout == layout, "recovery")
	renderer.free()


static func _expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)
