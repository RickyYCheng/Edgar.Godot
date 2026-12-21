# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## One small GPU texture per modified patch. An extra texel on all sides
## lets linear filtering sample across patch boundaries without a seam.

const SIDE := EdgarFogGrid.REGION_SIDE
const WEIGHTS := [1, 4, 6, 4, 1]

var image: Image
var texture: ImageTexture
var rect: Rect2i


func _init(region: Rect2i) -> void:
	rect = region
	var extent := rect.size + Vector2i(2, 2)
	image = Image.create_empty(extent.x, extent.y, false, Image.FORMAT_LA8)


func update(grid: EdgarFogGrid, dirty: Rect2i, opacity: float, smooth: bool) -> void:
	var pixels := rect.grow(1)
	var area := pixels.intersection(dirty)
	if not area.has_area():
		return
	var palette := [1.0, opacity, 0.0]
	if not texture:
		image.fill(Color(1, 1, 1, palette[grid.base_state]))
	var edge := grid.size - Vector2i.ONE
	var margin := 2 if smooth else 0
	var horizontal := PackedFloat32Array()
	horizontal.resize(area.size.x * (area.size.y + margin * 2))
	var samples := PackedFloat32Array()
	samples.resize(area.size.x + margin * 2)
	# Separable five-tap blur. Only sample cells within two steps of the dirty patch.
	for row in range(-margin, area.size.y + margin):
		var y := clampi(area.position.y + row, 0, edge.y)
		for i in samples.size():
			var x := clampi(area.position.x + i - margin, 0, edge.x)
			samples[i] = palette[grid.state_at(Vector2i(x, y))]
		for column in area.size.x:
			var alpha := samples[column]
			if smooth:
				for dx in range(1, 5):
					alpha += samples[column + dx] * WEIGHTS[dx]
			horizontal[(row + margin) * area.size.x + column] = alpha
	for row in area.size.y:
		for column in area.size.x:
			var index := row * area.size.x + column
			var alpha := horizontal[index]
			if smooth:
				for dy in range(1, 5):
					alpha += horizontal[index + dy * area.size.x] * WEIGHTS[dy]
				alpha /= 256.0
			var pixel := area.position + Vector2i(column, row) - pixels.position
			image.set_pixelv(pixel, Color(1, 1, 1, alpha))
	if texture:
		texture.update(image)
	else:
		texture = ImageTexture.create_from_image(image)
