extends EdgarMinimap2D

var exploration: EdgarFogGrid
var origin := Vector2.ZERO


func draw_marker(pixel: Vector2) -> void:
	var inset := Rect2(Vector2.ZERO, size).grow(-6)
	if inset.has_point(pixel):
		super(pixel)
		return
	var at := pixel.clamp(inset.position, inset.end)
	var arrow := Transform2D((pixel - at).angle(), at) * PackedVector2Array([
		Vector2(5, 0), Vector2(-5, -5), Vector2(-3, 0), Vector2(-5, 5)])
	draw_colored_polygon(arrow, marker_color)
	arrow.append(arrow[0])
	draw_polyline(arrow, ink_color, 1.4, true)


func draw_room(_room: Dictionary, polygon: PackedVector2Array) -> void:
	var center := polygon[0].lerp(polygon[2], 0.5)
	var state := EdgarFogGrid.State.VISIBLE
	if exploration:
		state = exploration.state_at(Vector2i((unproject(center) - origin).floor()))
	var radius := center.distance_to(polygon[0]) * 0.55
	var shape := PackedVector2Array()
	for i in 20:
		var angle := i * TAU / 20
		var extent := radius * (0.95 + 0.13 * sin(5.0 * angle))
		shape.append(center + Vector2.from_angle(angle) * extent * Vector2(1, 0.75))
	var land := [Color("dfa867"), Color("97b86b"), Color("72c861")][state] as Color
	draw_colored_polygon(shape, land)
	shape.append(shape[0])
	draw_polyline(shape, Color("734441"), 2, true)
	if state == EdgarFogGrid.State.HIDDEN:
		draw_string(ThemeDB.fallback_font, center + Vector2(-4, 6), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("734441"))
