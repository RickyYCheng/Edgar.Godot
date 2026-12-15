extends SceneTree
## Run with the expected package ID, or -- negative for the GD-only negative controls.

const GRAPH := "res://examples/shared/level.edgar-graph"
const LIMIT := "res://examples/shared/limit.tmj"
const BASIC := "res://examples/shared/basic.tmj"
var checks := 0
var failures := 0
var posts := []
var links := {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["gdscript", "managed", "native", "negative"]:
		printerr("Expected -- gdscript, -- managed, -- native or -- negative")
		quit(2)
		return
	var mode := StringName(args[0])
	var graph := load(GRAPH)
	var proxy := EdgarGodot.get_proxy()
	for path in [BASIC, LIMIT]:
		var raw: Dictionary = proxy.call("get_lnk", path)
		var link := EdgarGodotGenerator._normalize_link(raw)
		_check(link.boundary == raw.boundary and link.doors == raw.doors, "lossless " + path)
		links[path] = link
		print("LINK ", path, " ", link)
	if mode == &"negative":
		_negative(graph)
	else:
		if mode == &"gdscript":
			_geometry()
		var gen := EdgarGodotGenerator.from_resource(graph, mode)
		_check(gen != null and gen.get_backend() == mode, "explicit backend")
		var control := {}
		if gen:
			for key in [12345, 10]:
				control = gen.generate_layout_with_seed_injection(key)
				_verify(control, graph, "seed " + str(key))
				_check(control == gen.generate_layout_with_seed_injection(key), "reseed")
		await _minimap(graph, mode, control)
	print("SUMMARY ", mode, " checks=", checks, " failures=", failures)
	quit(1 if failures else 0)


func _minimap(graph: Resource, backend: StringName, control: Dictionary) -> void:
	var scene: Node = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	var renderer: EdgarRenderer2D = scene.get_node("EdgarRenderer2D")
	_check(renderer.level == graph and renderer.seed == 10, "default input")
	_check(renderer.generator != null and renderer.generator.get_backend() == backend, "installed kernel")
	# The scene ships with a complete layout AND tiles. Neither is evidence of generation.
	print("SERIALIZED ", _positions(renderer.layout))
	renderer.layout = {}
	renderer.anchor_offset = Vector2.INF
	for layer in renderer.tile_map_layers:
		layer.clear()
	renderer.post_process.connect(func(_r, layer, _name): posts.append(layer.name))
	root.add_child(scene)
	await process_frame
	await process_frame
	var result := renderer.layout
	_verify(result, graph, "main")
	for room in result.get("rooms", []):
		var node: Dictionary = graph.get_meta("nodes")[room.room]
		_check(room.is_pivot == node.is_pivot and room.edgar_layer == node.edgar_layer, "metadata")
		var copy: Dictionary = room.duplicate()
		copy.erase("is_pivot")
		copy.erase("edgar_layer")
		_check(control.get("rooms", []).has(copy), "main matches explicit seed 10")
		if room.template == LIMIT:
			_check(scene.edgar_renderer.get_room_cells(room).size() == 4200, "renderer inner loop")
	var counts := []
	for layer in renderer.tile_map_layers:
		counts.append(layer.get_used_cells().size())
		_check(posts.count(layer.name) == 1 and counts[-1] > 0, "fresh tiles " + layer.name)
	_check(counts.size() == 2 and renderer.anchor_offset.is_finite(), "both layers and pivot")
	print("RENDER ", backend, " anchor=", renderer.anchor_offset, " cells=", counts, " posts=", posts)
	scene.queue_free()
	await process_frame


func _positions(layout: Dictionary) -> Dictionary:
	var info := {}
	for room in layout.get("rooms", []):
		info[room.room] = [room.position, room.transformation]
	return info


func _geometry() -> void:
	var pts: Array[Vector2i] = []
	for p in links[LIMIT].boundary:
		pts.append(Vector2i(p))
	pts.reverse()
	var polygon: Variant = load("res://addons/edgar.godot/kernel/edgar.gdscript/edgar/geometry/polygon_grid_2d.gd").new(pts)
	var sides: Array = polygon.get_lines()
	var hits := []
	for i in sides.size():
		for j in range(i + 2, sides.size()):
			if i == 0 and j == sides.size() - 1:
				continue
			var hit: Variant = sides[i].intersection(sides[j])
			if hit:
				hits.append([i, j, hit.from, hit.to])
	print("GEOMETRY ", pts, " hits=", hits, " error=", polygon.error)
	_check(pts.size() == 10 and pts[0] == pts[4] and pts[0] != pts[-1] and hits.size() == 4, "shared vertex")
	_check(polygon.error.is_empty(), "one inner ring touching outer corner")
	if polygon.error.is_empty():
		for t in range(8):
			var shape: Variant = polygon.transform(t).translated(Vector2i(9, -4)).normalized()
			var actual := {}
			var area := 0
			for rect in shape.get_rectangles():
				area += rect.area
				for x in range(rect.a.x, rect.b.x):
					for y in range(rect.a.y, rect.b.y):
						actual[Vector2i(x, y)] = true
			var expected := _cells(shape.get_points(), Vector2.ZERO)
			_check(area == 263 and actual.size() == area and actual == expected, "exact partition t=%d" % t)
			print("PARTITION ", t, " area=", area, " distinct=", actual.size(), " oracle=", expected.size())
	_case("unit hole", [0,0, 1,0, 1,1, 0,1, 0,0, -1,0, -1,2, 2,2, 2,-1, 0,-1], true)
	_case("adjacent corners", [0,0, 0,2, 2,2, 2,0], true)
	_case("explicit close", [0,0, 0,2, 2,2, 2,0, 0,0], false)
	_case("adjacent duplicate", [0,0, 0,2, 0,2, 2,2, 2,0], false)
	_case("crossing", [0,0, 0,4, 4,4, 4,1, -1,1, -1,0], false)
	_case("T junction", [0,0, 0,4, 4,4, 4,1, 0,1, 0,2, 2,2, 2,0], false)
	_case("overlap", [0,0, 0,4, 4,4, 4,0, 1,0, 1,1, 3,1, 3,0], false)
	_case("two touching solids", [0,0, 0,2, 2,2, 2,0, 0,0, 0,-2, -2,-2, -2,0], false)
	# Net signed area 12 - 1 > 0, but the small rectangle is outside the large one.
	_case("external opposite rings", [0,0, 0,3, 4,3, 4,0, 0,0, -1,0, -1,-1, 0,-1], false)
	_case("two joins", [0,0, 1,0, 1,1, 0,1, 0,0, -1,0, -1,6, 5,6, 5,5,
		4,5, 4,4, 5,4, 5,5, 6,5, 6,-1, 0,-1], false)
	var skew: Dictionary = links[LIMIT].duplicate(true)
	skew.boundary[1] = Vector2(70.5, -1)
	_check(EdgarGodotGenerator._normalize_link(skew).is_empty(), "no fractional truncation")


func _case(label: String, coords: Array, valid: bool) -> void:
	var vertices: Array[Vector2i] = []
	for i in range(0, coords.size(), 2):
		vertices.append(Vector2i(coords[i], coords[i + 1]))
	var shape: Variant = load("res://addons/edgar.godot/kernel/edgar.gdscript/edgar/geometry/polygon_grid_2d.gd").new(vertices)
	print("CASE ", label, " ", shape.error if shape.error else "valid")
	_check(shape.error.is_empty() == valid, label)


func _negative(graph: Resource) -> void:
	var layers := [{BASIC: links[BASIC]}, {LIMIT: links[LIMIT]}]
	var basic: Dictionary = links[BASIC]
	var cases := {
		"cross": PackedVector2Array([Vector2(-1,0), Vector2(-1,1), Vector2(4,1),
			Vector2(4,4), Vector2(0,4), Vector2.ZERO]),
		"closed": basic.boundary + PackedVector2Array([basic.boundary[0]]),
		"fraction": PackedVector2Array([Vector2(0,16), Vector2.ZERO, Vector2(16.5,0), Vector2(16.5,16)]),
		"external": PackedVector2Array([Vector2(0,-1), Vector2(-1,-1), Vector2(-1,0), Vector2.ZERO,
			Vector2(4,0), Vector2(4,3), Vector2(0,3), Vector2.ZERO]),
	}
	for label in cases:
		print("EXPECT rejection: ", label)
		var mixed := layers.duplicate(true)
		mixed[0][label] = {"boundary": cases[label], "doors": []}
		_check(EdgarGodotGenerator.cons(graph.get_meta("nodes"), graph.get_meta("edges"),
			mixed, 0, 2, -1, &"gdscript") == null, "reject entire layer: " + label)
	var gen := EdgarGodotGenerator.cons(graph.get_meta("nodes"), graph.get_meta("edges"),
		layers, 0, 2, -1, &"gdscript")
	_check(gen != null, "original input still accepted")
	if gen:
		_verify(gen.generate_layout_with_seed_injection(10), graph, "recovery")


# Independent cell-center parity, not the kernel partitioner.
func _cells(points: Array, pos: Vector2) -> Dictionary:
	var cells := {}
	var bounds := Rect2(Vector2(points[0]), Vector2.ZERO)
	for p in points:
		bounds = bounds.expand(Vector2(p))
	for x in range(int(bounds.position.x), int(bounds.end.x)):
		for y in range(int(bounds.position.y), int(bounds.end.y)):
			var inside := false
			for i in points.size():
				var a := Vector2(points[i - 1])
				var b := Vector2(points[i])
				if a.x == b.x and a.x > x and (a.y > y) != (b.y > y):
					inside = not inside
			if inside:
				cells[Vector2i(x, y) + Vector2i(pos)] = true
	return cells


func _verify(layout: Dictionary, graph: Resource, label: String) -> void:
	var nodes: Dictionary = graph.get_meta("nodes")
	var remaining := nodes.keys()
	var expected := []
	for edge in graph.get_meta("edges"):
		expected.append([edge.from_node, edge.to_node])
		expected.append([edge.to_node, edge.from_node])
	var doors := {}
	var occupied := {}
	var limit_pos := Vector2.INF
	for r in layout.get("rooms", []):
		_check(remaining.has(r.room), "unique room")
		remaining.erase(r.room)
		var template := LIMIT if r.room == "Room Limit" else BASIC
		var link: Dictionary = links[template]
		_check(r.template == template and not r.is_corridor and r.position == r.position.round(), "template")
		_check(r.transformation in link.transformations, "allowed transform")
		var scale := Vector2(1, -1) if r.transformation == 4 else Vector2.ONE
		var segments := []
		for i in link.boundary.size():
			segments.append(_segment(link.boundary[i-1] * scale, link.boundary[i] * scale))
		for i in r.outline.size():
			segments.erase(_segment(r.outline[i-1], r.outline[i]))
		_check(segments.is_empty() and r.outline.size() == link.boundary.size(), "exact outline edges")
		var cells := _cells(r.outline, r.position)
		if template == LIMIT:
			limit_pos = r.position
		_check(cells.size() == (263 if template == LIMIT else 256), "wall/solid area")
		occupied.merge(cells)
		for d in r.doors:
			var key := [d.from_room, d.to_room]
			_check(d.from_room == r.room and expected.has(key), "exact edge")
			expected.erase(key)
			var a: Vector2 = d.door_line.from
			var b: Vector2 = d.door_line.to
			var allowed := false
			for line in link.doors:
				if _segment(a, b) == _segment(line[0] * scale, line[1] * scale):
					allowed = true
			var wall := false
			for i in r.outline.size():
				var p: Vector2 = r.outline[i-1]
				var q: Vector2 = r.outline[i]
				if a.clamp(p.min(q), p.max(q)) == a and b.clamp(p.min(q), p.max(q)) == b:
					wall = true
			_check(allowed and wall and a.distance_to(b) == 3, "exact opening on wall")
			doors[key] = [a + r.position, b + r.position]
	_check(remaining.is_empty() and nodes.size() == 4 and expected.is_empty() and doors.size() == 6, "complete " + label)
	for pair in doors:
		var line: Array = doors[pair]
		_check(doors.get([pair[1], pair[0]]) == [line[1], line[0]], "opposite world endpoints")
	_check(occupied.size() == 1031, "no cell overlap")
	for room in layout.get("rooms", []):
		if room.template == BASIC:
			var inside := Rect2(limit_pos, Vector2(70, 60))
			var local := _cells(room.outline, room.position)
			_check(local.keys().all(func(p): return inside.has_point(Vector2(p))), "inside limit")
	print("LAYOUT ", label, " ", _positions(layout), " cells=", occupied.size(), " doors=", doors)


func _segment(a: Vector2, b: Vector2) -> Array:
	return [a, b] if a < b else [b, a]
