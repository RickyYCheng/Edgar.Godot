class_name TransformationGrid2D
extends RefCounted

enum { IDENTITY, ROTATE_90, ROTATE_180, ROTATE_270, MIRROR_X, MIRROR_Y, DIAGONAL_13, DIAGONAL_24 }

static func get_all() -> Array[int]:
	return [IDENTITY, ROTATE_90, ROTATE_180, ROTATE_270, MIRROR_X, MIRROR_Y, DIAGONAL_13, DIAGONAL_24]

static func get_rotations(include_identity: bool = true) -> Array[int]:
	if include_identity:
		return [IDENTITY, ROTATE_90, ROTATE_180, ROTATE_270]
	return [ROTATE_90, ROTATE_180, ROTATE_270]

static func transform(p: Vector2i, operation: int) -> Vector2i:
	assert(operation >= IDENTITY and operation <= DIAGONAL_24, "Unknown transformation.")
	match operation:
		ROTATE_90: return Vector2i(p.y, -p.x)
		ROTATE_180: return -p
		ROTATE_270: return Vector2i(-p.y, p.x)
		MIRROR_X: return Vector2i(p.x, -p.y)
		MIRROR_Y: return Vector2i(-p.x, p.y)
		DIAGONAL_13: return Vector2i(p.y, p.x)
		DIAGONAL_24: return Vector2i(-p.y, -p.x)
		_: return p

static func rotate(p: Vector2i, degrees: int) -> Vector2i:
	assert(degrees % 90 == 0, "Expected a multiple of 90 degrees.")
	return transform(p, posmod(degrees, 360) / 90)

static func manhattan_distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)
