# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends SceneTree
## Render the actual game viewport with the non-headless engine.
## --script res://tests/visual/preview.gd -- <output directory> [page indices...]

const Guide := preload("../../examples/shared/guide.gd")


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless" or not DirAccess.dir_exists_absolute(args[0]):
		printerr("Use an isolated graphical session and supply an existing output directory.")
		quit(2)
		return
	var pages: Array[int] = []
	for value in args.slice(1):
		if not value.is_valid_int() or int(value) < 0 or int(value) >= Guide.SCENES.size():
			printerr("Unknown example page: ", value)
			quit(2)
			return
		if int(value) not in pages:
			pages.append(int(value))
	if pages.is_empty():
		pages.append(0)
	for page in pages:
		if change_scene_to_file(Guide.SCENES[page]) != OK:
			quit(1)
			return
		await scene_changed
		await create_timer(1.1).timeout
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if not image or image.is_empty() or image.save_png(args[0].path_join("page-%d.png" % page)) != OK:
			quit(1)
			return
	print("Rendered %d example pages." % pages.size())
	quit()
