extends Control

signal page_selected(index: int)
signal reroll_requested

const INK := Color("28233e")
const CREAM := Color("fff4ca")
const GOLD := Color("ffdb56")
const TITLE := preload("ink/title.svg")
const TAG := preload("ink/tag.svg")
const FERN := preload("ink/fern.svg")
const CHART := preload("ink/chart.svg")
const STAR := preload("ink/star.svg")
const PAGES := ["Chart", "Fog", "Streaming", "Tiles", "Graph", "Scenes", "Co-op"]
const CAPTIONS := ["The tide atlas", "Lantern watch", "Drifting shores", "Under the ink", "Shuffled islands", "Twin harbours", "Signal flags"]
const HINTS := ["Arrows pan chart   •   + / − zoom", "R  Reset   U  Reveal   V  Toggle fog",
	"Approach islands to load them", "V  Wall shadows    •    Space  Switch tiles", "G  New chain    •    Click a balloon to visit",
	"Cross the bridge    •    Space  Inspect doors", "H  Host   J  Join local   C  Leave"]

var page := 0
var collected := 0
var total := 3
var chart_seed := 10
var status := ""
var bold := FontVariation.new()
var buttons: Array[Button] = []


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 1.0
	for i in PAGES.size():
		var button := _button("%d  %s" % [i + 1, PAGES[i]], i == page)
		button.pressed.connect(page_selected.emit.bind(i))
		button.tooltip_text = CAPTIONS[i]
		buttons.append(button)
	var x := 640.0
	for button in buttons:
		x -= (button.size.x + 6) / 2
	for button in buttons:
		button.position = Vector2(x + 3, 655)
		x += button.size.x + 6
	var die := _button("G   New tide", true)
	die.position = Vector2(1124, 195)
	die.pressed.connect(reroll_requested.emit)


func _box(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = INK
	box.set_border_width_all(3)
	box.set_corner_radius_all(14)
	box.set_content_margin_all(10)
	box.content_margin_left = 15
	box.content_margin_right = 15
	box.shadow_color = INK
	box.shadow_offset = Vector2(0, 4)
	box.shadow_size = 1
	return box


func _button(caption: String, active: bool) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", bold)
	button.add_theme_font_size_override("font_size", 16)
	for state in ["normal", "pressed", "hover"]:
		var fill := GOLD if active else CREAM
		if state == "hover":
			fill = Color("ffb557")
		if state == "pressed":
			fill = Color("ff8759")
		button.add_theme_stylebox_override(state, _box(fill))
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", INK)
	add_child(button)
	button.reset_size()
	button.pivot_offset = button.size / 2
	button.mouse_entered.connect(func(): button.scale = Vector2.ONE * 1.04)
	button.mouse_exited.connect(func(): button.scale = Vector2.ONE)
	return button


func _caption(at: Vector2, words: String, px: int, color: Color, stroke := 0) -> void:
	var start := at - Vector2(bold.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5, 0)
	if stroke > 0:
		draw_string_outline(bold, start, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, stroke, INK)
	draw_string(bold, start, words, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _draw() -> void:
	draw_texture_rect(FERN, Rect2(-10, 507, 225, 212), false)
	draw_texture_rect(FERN, Rect2(1065, 507, -225, 212), false)
	draw_texture_rect(TITLE, Rect2(18, 12, 337, 94), false)
	draw_texture_rect(TAG, Rect2(62, 98, 246, 43), false)
	_caption(Vector2(185, 125), CAPTIONS[page].to_upper(), 17, CREAM, 3)
	draw_texture_rect(CHART, Rect2(1021, 12, 240, 171), false)
	_caption(Vector2(1141, 147), "TIDE  %04d" % chart_seed, 14, INK)
	draw_texture_rect(STAR, Rect2(1017, 194, 42, 42), false)
	_caption(Vector2(1087, 224), "%d / %d" % [collected, total], 22, CREAM, 6)
	var hint: String = "WASD / click to sail    •    " + HINTS[page]
	if collected == total and total > 0:
		hint = "All stars aboard!    •    G  Set sail again"
	_caption(Vector2(640, 633), hint, 18, CREAM, 6)
	if not status.is_empty():
		_caption(Vector2(640, 60), status, 18, CREAM, 6)
