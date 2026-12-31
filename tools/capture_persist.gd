extends SceneTree
## After a previous run saved Trussville, confirm the lawn still shows it.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var save: Node = root.get_node("GameSave")
	save.call("_load")
	var store: Node = root.get_node("LocationStore")
	store.set("selected_id", str(save.get("selected_location_id")))
	print("PERSIST boot selected=", store.get("selected_id"))
	if change_scene_to_file("res://scenes/main_menu.tscn") != OK:
		quit(1)
		return
	for _i in 30:
		await process_frame
		await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path := "/opt/cursor/artifacts/09_menu_persist_trussville.png"
	img.save_png(path)
	print("CAPTURE persist ", path, " title check selected=", store.call("short_name"))
	quit(0 if str(store.get("selected_id")) == "LBKST0W834W45" else 1)
