extends SceneTree
## Render the actual game viewport with the non-headless engine.
## --script res://tests/visual/preview.gd -- <output directory> [page indices...]

func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var directory := args[0]
	var pages := args.slice(1)
	if pages.is_empty():
		pages.append("0")
	for page in pages:
		var path: String = preload("../../examples/shared/guide.gd").SCENES[int(page)]
		if change_scene_to_file(path) != OK:
			quit(1)
			return
		await scene_changed
		await create_timer(1.1).timeout
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image.save_png(directory.path_join("page-%s.png" % page)) != OK:
			quit(1)
			return
	quit()
