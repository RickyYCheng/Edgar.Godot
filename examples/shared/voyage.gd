extends Node2D

enum Page { CHART, FOG, STREAMING, TILES, GRAPH, SCENES, NETWORK }

const SCENES := [
	"res://examples/minimap/minimap-test.tscn",
	"res://examples/fog_of_war/fow-test.tscn",
	"res://examples/loadable/loadable_test.tscn",
	"res://examples/custom_renderer/edgar_renderer_2d.tscn",
	"res://examples/random_graph/random_graph_test.tscn",
	"res://examples/scene_2d/scene_room_level_test.tscn",
	"res://examples/network/network_test.tscn",
]
const Island := preload("island.gd")
const DoorBridge := preload("../scene_2d/door_bridge.gd")
const STAR := preload("ink/star.svg")
const BUOY := preload("ink/buoy.svg")
const PAYLOAD := preload("../loadable/payload.tscn")
const PROJECTION := Transform2D(Vector2(23, 3), Vector2(0, 15), Vector2.ZERO)

@export var page := Page.CHART
@onready var edgar_renderer = $EdgarRenderer2D
@onready var stage: Node2D = $Stage
@onready var islands := $Stage/Islands
@onready var courier := $Stage/Courier
@onready var fog := $Stage/Fog
@onready var chart := $Logbook/Chart
@onready var hud := $Logbook
@onready var survey := $Stage/Survey
@onready var flora := $Stage/Flora

var _prizes: Array[Sprite2D] = []
var _destination := Vector2.INF
var _bridge: DoorBridge
var _centers: Array[Vector2] = []
var _chunks: Array[LoadableEdgarRenderer2D] = []
var _sailing_area := Rect2()


func _enter_tree() -> void:
	$Logbook.page = page
	$Sea.palette = page
	$Sky.night = page == Page.FOG


func _ready() -> void:
	hud.page_selected.connect(_open)
	hud.reroll_requested.connect(_reroll)
	chart.cell_pressed.connect(func(cell): _aim(PROJECTION * cell))
	chart.renderer = edgar_renderer
	chart.excluded_layers = PackedInt32Array([1])
	if page == Page.STREAMING:
		# The parent generates topology only. Each chunk owns its entire tile layer.
		edgar_renderer.tile_map_layers.clear()
	_generate(edgar_renderer.seed)


func _open(index: int) -> void:
	get_tree().change_scene_to_file(SCENES[index])


func _reroll() -> void:
	_generate((edgar_renderer.seed + 1) % 10000)


func _generate(value: int) -> void:
	edgar_renderer.seed = value
	if not edgar_renderer.generate_and_render():
		_status("No route this tide. Press G to try again.")
		return
	for node in islands.get_children():
		islands.remove_child(node)
		node.queue_free()
	_chunks.clear()
	_bridge = null
	_centers.clear()
	_prizes.clear()
	_destination = Vector2.INF
	courier.wakes.clear()
	courier.velocity = Vector2.ZERO
	hud.chart_seed = value
	hud.collected = 0
	var rooms: Array = edgar_renderer.layout.rooms.filter(func(room): return int(room.edgar_layer) == 0)
	rooms.sort_custom(func(a,b): return a.position.x < b.position.x)
	var bounds := Rect2()
	for i in rooms.size():
		var room: Dictionary = rooms[i]
		var center: Vector2 = PROJECTION * edgar_renderer.room_center(room)
		_centers.append(center)
		if i == 0:
			bounds.position = center
		bounds = bounds.expand(center)
		if page == Page.STREAMING:
			_add_chunk(room, center, i)
		else:
			_add_island(islands, center, i)
		_add_prize(center, i)
	if page == Page.SCENES and rooms.size() == 2 and not rooms[0].doors.is_empty():
		var line: Dictionary = rooms[0].doors[0].door_line
		var door := Vector2(rooms[0].position) + Vector2(edgar_renderer.cell_offset())
		door += Vector2(line.from).lerp(line.to, 0.5)
		_bridge = DoorBridge.new(PROJECTION * door, _centers[0], _centers[1])
		islands.add_child(_bridge)
	hud.total = _prizes.size()
	var fit := bounds.size + Vector2(360, 304)
	var factor := minf(1.12, minf(1190.0 / fit.x, 493.0 / fit.y))
	stage.scale = Vector2.ONE * factor
	stage.position = Vector2(640, 397) - bounds.get_center() * factor
	_sailing_area = Rect2(Vector2(52, 155), Vector2(1176, 437))
	courier.position = stage.to_local(Vector2(519, 548))
	if page == Page.STREAMING:
		courier.position = bounds.get_center() + Vector2(-115, 144)
		for chunk in _chunks:
			chunk.refresh_streaming()
	for layer: TileMapLayer in [survey, flora]:
		layer.transform = PROJECTION * Transform2D.IDENTITY.scaled(Vector2.ONE / Vector2(layer.tile_set.tile_size))
	_configure_fog()
	_set_survey(page == Page.TILES)
	hud.queue_redraw()


func _add_island(parent: Node, center: Vector2, index: int) -> void:
	var island := Island.new()
	island.index = index % 3
	island.position = center
	parent.add_child(island)


func _add_chunk(room: Dictionary, center: Vector2, index: int) -> void:
	var chunk := LoadableEdgarRenderer2D.new()
	chunk.payload_scene = PAYLOAD
	chunk.layout = {"rooms": [room]}
	chunk.anchor_offset = edgar_renderer.anchor_offset
	chunk.stream_mode = LoadableEdgarRenderer2D.StreamMode.TARGET
	chunk.target = courier
	chunk.bounds = Rect2(center - Vector2(172, 113), Vector2(344, 226))
	chunk.preload_margin = 60
	chunk.unload_margin = 78
	var buoy := Sprite2D.new()
	buoy.texture = BUOY
	buoy.position = center + Vector2(0, -16)
	buoy.scale = Vector2.ONE * 0.48
	islands.add_child(buoy)
	chunk.content_unloaded.connect(buoy.show)
	chunk.post_process.connect(_decorate_chunk)
	chunk.content_loaded.connect(func(payload):
		buoy.hide()
		_add_island(payload, center, index)
		var layer: TileMapLayer = payload.get_node("col")
		layer.z_index = 1
		layer.transform = PROJECTION * Transform2D.IDENTITY.scaled(Vector2.ONE / Vector2(layer.tile_set.tile_size)))
	islands.add_child(chunk)
	_chunks.append(chunk)


func _decorate_chunk(renderer: EdgarRenderer2D, layer: TileMapLayer, _source: String) -> void:
	edgar_renderer.decorate_layer(layer, renderer.layout.rooms)


func _add_prize(center: Vector2, index: int) -> void:
	var star := Sprite2D.new()
	star.texture = STAR
	star.scale = Vector2.ONE * 0.44
	star.position = center + Vector2(0, 67)
	star.z_index = 3
	islands.add_child(star)
	_prizes.append(star)
	var float_tween := star.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	float_tween.tween_property(star, "position:y", center.y + 55, 0.74 + index * 0.05)
	float_tween.tween_property(star, "position:y", center.y + 67, 0.74 + index * 0.05)


func _configure_fog() -> void:
	var area: Rect2 = (stage.transform * PROJECTION).affine_inverse() * Rect2(0, 0, 1280, 720)
	var origin := Vector2i(area.position.floor()) - Vector2i.ONE
	fog.centered = false
	fog.tile_size = 16
	fog.width = (ceili(area.size.x) + 3) * fog.tile_size
	fog.height = (ceili(area.size.y) + 3) * fog.tile_size
	fog.transform = Transform2D(PROJECTION.x / 16, PROJECTION.y / 16, PROJECTION * Vector2(origin))
	fog.visible = page == Page.FOG
	chart.origin = Vector2(origin)
	chart.exploration = fog.field
	fog.refog_all()


func _set_survey(enabled: bool) -> void:
	survey.visible = enabled
	fog.blocker_layer = survey if enabled else null
	fog.blocker_property = &"solid"
	fog.refresh_observer()
	$Stage/Outlines.renderer = edgar_renderer
	$Stage/Outlines.visible = enabled
	$Stage/Outlines.queue_redraw()
	islands.visible = not enabled
	flora.visible = not enabled and page != Page.STREAMING


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT: _aim(stage.get_global_transform_with_canvas().affine_inverse() * event.position)
			MOUSE_BUTTON_WHEEL_UP: chart.zoom *= 1.2
			MOUSE_BUTTON_WHEEL_DOWN: chart.zoom /= 1.2
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode >= KEY_1 and event.keycode <= KEY_7:
		_open(event.keycode - KEY_1)
		return
	match event.keycode:
		KEY_G: _reroll()
		KEY_U: fog.unfog_all()
		KEY_R:
			fog.refog_all()
			fog.refresh_observer()
		KEY_V: fog.visible = not fog.visible
		KEY_SPACE:
			if page in [Page.TILES, Page.SCENES]:
				_set_survey(not survey.visible)
		KEY_HOME:
			chart.pan = Vector2.ZERO
			chart.zoom = 1
		KEY_EQUAL, KEY_PLUS: chart.zoom *= 1.2
		KEY_MINUS: chart.zoom /= 1.2
	chart.queue_redraw()


func sail_to_room(id: String) -> void:
	for room in edgar_renderer.layout.rooms:
		if room.room == id:
			_aim(PROJECTION * edgar_renderer.room_center(room))
			return


func _aim(point: Vector2) -> void:
	$Chimes.ping()
	_destination = stage.to_local(stage.to_global(point).clamp(_sailing_area.position, _sailing_area.end))
	for i in _centers.size():
		if _prizes[i].visible and _centers[i].distance_to(point) < 45:
			_destination = _prizes[i].position
			break
	var ripple := Line2D.new()
	ripple.width = 3
	ripple.default_color = Color("fffad0")
	ripple.antialiased = true
	ripple.closed = true
	for i in 32:
		ripple.add_point(Vector2.from_angle(i * TAU / 32) * Vector2(23, 14))
	ripple.position = _destination
	ripple.z_index = 6
	stage.add_child(ripple)
	var tween := ripple.create_tween().set_parallel()
	tween.tween_property(ripple, "scale", Vector2.ONE * 1.6, 0.48)
	tween.tween_property(ripple, "modulate:a", 0.0, 0.48)
	tween.chain().tween_callback(ripple.queue_free)


func _on_land(point: Vector2) -> bool:
	if _bridge and _bridge.contains(point):
		return true
	for center in _centers:
		if ((point - center) / Vector2(135, 76)).length_squared() < 1.0:
			return true
	return false


func _process(delta: float) -> void:
	var input := Vector2(int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A)),
			int(Input.is_key_pressed(KEY_S)) - int(Input.is_key_pressed(KEY_W)))
	var course := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if not course.is_zero_approx():
		chart.pan += course * 15 * delta / chart.zoom
	var speed: float = 320.0 / stage.scale.x
	var next: Vector2 = courier.position
	if not input.is_zero_approx():
		_destination = Vector2.INF
		next += input.normalized() * speed * delta
	elif _destination.is_finite():
		next = next.move_toward(_destination, speed * delta)
		if next == _destination:
			_destination = Vector2.INF
	next = stage.to_local(stage.to_global(next).clamp(_sailing_area.position, _sailing_area.end))
	courier.velocity = (next - courier.position) / maxf(delta, 0.00001)
	courier.position = next
	courier.on_land = islands.visible and _on_land(next)
	if islands.visible:
		_check_stars(next)
	if page == Page.STREAMING:
		var active := _chunks.filter(func(chunk): return chunk.is_loaded()).size()
		_status("%d / %d shores loaded" % [active, _chunks.size()])


func _check_stars(point: Vector2) -> void:
	for i in _prizes.size():
		if _prizes[i].visible and _prizes[i].position.distance_to(point) < 42:
			_collect(i)


func _collect(index: int) -> void:
	_show_award(index)


func _show_award(index: int) -> void:
	_prizes[index].hide()
	courier.celebrate()
	hud.collected += 1
	$Chimes.pickup(hud.collected, hud.total)
	hud.queue_redraw()


func _status(message: String) -> void:
	if message != hud.status:
		hud.status = message
		hud.queue_redraw()
