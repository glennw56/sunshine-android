extends SceneTree
## Regression still: Explore patio after the location work.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var store: Node = root.get_node("LocationStore")
	store.call("select", "L4CK6YWGT5XQX")
	if change_scene_to_file("res://scenes/explore/explore_3d.tscn") != OK:
		push_error("EXPLORE FAIL load")
		quit(1)
		return
	for _i in 90:
		await process_frame
		await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path := "/opt/cursor/artifacts/10_explore_patio.png"
	img.save_png(path)
	var cams := current_scene.get_node_or_null("ReviewCameras") if current_scene else null
	print("EXPLORE shot ", path, " cameras=", cams != null, " scene=", current_scene.scene_file_path if current_scene else "")
	quit(0 if cams != null else 1)
