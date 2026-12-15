extends RefCounted

static var requests: Array[String] = []
static var link: Dictionary


static func get_lnk(template: String) -> Dictionary:
	requests.append(template)
	return link


static func get_anchor(_template: String) -> Vector2:
	return Vector2.ZERO


static func load_room(_template: String, _processor: String = "") -> Node:
	return null
