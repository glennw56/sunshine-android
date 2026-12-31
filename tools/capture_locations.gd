extends SceneTree
## Portrait proof: store picker, both locations, menu, cart. No checkout POST.

const OUT := "/opt/cursor/artifacts"

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var save: Node = root.get_node("GameSave")
	var store: Node = root.get_node("LocationStore")
	save.set("selected_location_id", "")
	save.call("persist")
	store.set("selected_id", "")
	store.set("continue_to_order", false)

	if not await _scene("res://scenes/main_menu.tscn", "main_menu.tscn"):
		return
	await _shot("01_menu_no_location.png")

	store.set("continue_to_order", true)
	if not await _scene("res://scenes/store/store_info.tscn", "store_info.tscn"):
		return
	await store.call("refresh_from_square")
	await _wait(20)
	await _shot("02_store_picker.png")

	store.call("select", "L4CK6YWGT5XQX")
	await _wait(8)
	await _shot("03_store_irondale.png")

	if not await _scene("res://scenes/order/order.tscn", "order.tscn"):
		return
	await _wait_menu()
	await _shot("04_order_irondale_menu.png")
	await _open_cart()
	await _shot("05_cart_irondale.png")
	_print_payload("Irondale")

	store.call("select", "LBKST0W834W45")
	store.set("continue_to_order", false)
	if not await _scene("res://scenes/store/store_info.tscn", "store_info.tscn"):
		return
	await store.call("refresh_from_square")
	await _wait(16)
	await _shot("06_store_trussville.png")

	if not await _scene("res://scenes/order/order.tscn", "order.tscn"):
		return
	await _wait_menu()
	await _shot("07_order_trussville_menu.png")
	await _open_cart()
	await _shot("08_cart_trussville.png")
	_print_payload("Trussville")

	## Persistence: reload GameSave from disk.
	save.call("_load")
	var remembered := str(save.get("selected_location_id"))
	print("PERSIST selected_location_id=", remembered)
	if remembered != "LBKST0W834W45":
		push_error("CAPTURE FAIL persist")
		quit(1)
		return
	print("CAPTURE locations ok")
	quit(0)


func _scene(path: String, needle: String) -> bool:
	if change_scene_to_file(path) != OK:
		push_error("CAPTURE FAIL load " + path)
		quit(1)
		return false
	for _i in 90:
		await process_frame
		if current_scene and str(current_scene.scene_file_path).ends_with(needle):
			await _wait(10)
			return true
	push_error("CAPTURE FAIL scene " + needle)
	quit(1)
	return false


func _wait(frames: int) -> void:
	for _i in frames:
		await process_frame
		await RenderingServer.frame_post_draw


func _wait_menu() -> void:
	var orders: Node = root.get_node("OrderClient")
	for _i in 180:
		await process_frame
		if orders.call("has_menu"):
			await _wait(16)
			return
	await _wait(8)


func _open_cart() -> void:
	var orders: Node = root.get_node("OrderClient")
	var drinks: Array = orders.call("drinks")
	if not drinks.is_empty() and drinks[0] is Dictionary:
		orders.call("clear_cart")
		orders.call("add_cart_item", str(drinks[0].get("id", "")), {}, 1, PackedStringArray(), true)
	orders.get("cart")["name"] = "Test Guest"
	if current_scene and current_scene.has_method("_set_tab"):
		current_scene.call("_set_tab", 1)
	await _wait(16)


func _print_payload(label: String) -> void:
	var orders: Node = root.get_node("OrderClient")
	var payload: Dictionary = orders.call("checkout_payload")
	print("CAPTURE ", label, " checkout location_id=", payload.get("location_id", ""), " items=", (payload.get("items", []) as Array).size())


func _shot(filename: String) -> void:
	await _wait(4)
	var img: Image = root.get_texture().get_image()
	if img == null:
		push_error("CAPTURE FAIL image " + filename)
		quit(1)
		return
	var path := OUT.path_join(filename)
	var err := img.save_png(path)
	print("CAPTURE ", filename, " ", img.get_width(), "x", img.get_height(), " err=", err)
