extends Control
## Each balloon represents a room in the generated graph. The mooring is
## the containment ring. Lines use room IDs even when placement flips the route.

signal room_selected(id: String)

const BALLOON := preload("../shared/ink/balloon.svg")
const MOORING := preload("../shared/ink/mooring.svg")
const INK := Color("28233e")

@export var renderer: EdgarRenderer2D
var stops: Array[String] = []
var edges: Array = []
var _time := 0.0
var _hover := ""


func _ready() -> void:
	renderer.layout_generated.connect(_read_graph)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	mouse_exited.connect(func(): _hover = "")


func _read_graph(_layout: Dictionary) -> void:
	stops.clear()
	_hover = ""
	var nodes: Dictionary = renderer.level.get_meta("nodes")
	for id in nodes:
		if nodes[id].is_pivot:
			stops.push_front(id)
		else:
			stops.append(id)
	edges = renderer.level.get_meta("edges")


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _point(i: int) -> Vector2:
	return size * 0.5 + Vector2((i - (stops.size() - 1) * 0.5) * 150, 6 * sin(_time * 1.8 + i * 2.5))


func _hit(at: Vector2) -> String:
	for i in range(1, stops.size()):
		if Rect2(_point(i) - Vector2(40, 47), Vector2(80, 107)).has_point(at):
			return stops[i]
	return ""


func _has_point(at: Vector2) -> bool:
	return not _hit(at).is_empty()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_hover = _hit(event.position)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _hover:
		room_selected.emit(_hover)
		accept_event()


func _draw() -> void:
	for edge in edges:
		var a := _point(stops.find(edge.from_node))
		var b := _point(stops.find(edge.to_node))
		var line := PackedVector2Array()
		for i in 21:
			var fraction := float(i) / 20
			line.append(a.lerp(b, fraction) + Vector2.DOWN * sin(fraction * PI) * 22)
		draw_polyline(line, INK, 6, true)
		draw_polyline(line, Color("fff2ad"), 2.3, true)
	for i in stops.size():
		var point := _point(i)
		if i == 0:
			draw_texture_rect(MOORING, Rect2(point - Vector2(38, 40), Vector2(76, 80)), false)
			continue
		var factor := 1.13 if _hover == stops[i] else 1.0
		draw_set_transform(point, 0, Vector2.ONE * factor)
		draw_texture_rect(BALLOON, Rect2(-43, -43, 86, 113), false)
		draw_string(ThemeDB.fallback_font, Vector2(-16, 6), str(i), HORIZONTAL_ALIGNMENT_CENTER,
			32, 18, Color("fff4c7"))
	draw_set_transform(Vector2.ZERO)
