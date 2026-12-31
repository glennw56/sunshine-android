extends SceneTree
## Headless location picker / hours / checkout payload checks. No live payment.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var fails := 0
	var store: Node = root.get_node("LocationStore")
	var orders: Node = root.get_node("OrderClient")
	var save: Node = root.get_node("GameSave")

	store.call("select", "L4CK6YWGT5XQX")
	if str(store.get("selected_id")) != "L4CK6YWGT5XQX":
		push_error("FAIL select Irondale")
		fails += 1
	if str(save.get("selected_location_id")) != "L4CK6YWGT5XQX":
		push_error("FAIL persist Irondale")
		fails += 1

	var iron: Dictionary = store.call("info_for", "L4CK6YWGT5XQX")
	if str(iron.get("address_line", "")).find("2231 1st Ave S") < 0:
		push_error("FAIL Irondale address %s" % iron.get("address_line", ""))
		fails += 1
	if str(iron.get("maps_url", "")).find("maps.google.com") < 0:
		push_error("FAIL Irondale maps")
		fails += 1

	store.call("select", "LBKST0W834W45")
	if str(save.get("selected_location_id")) != "LBKST0W834W45":
		push_error("FAIL persist Trussville")
		fails += 1
	var truss: Dictionary = store.call("info_for", "LBKST0W834W45")
	if str(truss.get("address_line", "")).find("101 Beech St") < 0:
		push_error("FAIL Trussville address %s" % truss.get("address_line", ""))
		fails += 1

	await store.call("refresh_from_square")
	iron = store.call("info_for", "L4CK6YWGT5XQX")
	truss = store.call("info_for", "LBKST0W834W45")
	var iron_hours := str(store.call("hours_status_text", "L4CK6YWGT5XQX"))
	var truss_hours := str(store.call("hours_status_text", "LBKST0W834W45"))
	print("IRON HOURS\n", iron_hours)
	print("TRUSS HOURS\n", truss_hours)
	print("IRON PHONE ", iron.get("phone", ""))
	print("TRUSS PHONE ", truss.get("phone", ""))
	if iron_hours.find("Hours unavailable") >= 0 or iron_hours.strip_edges() == "":
		push_error("FAIL Irondale hours missing from Square")
		fails += 1
	if truss_hours.find("Hours unavailable") >= 0 or truss_hours.strip_edges() == "":
		push_error("FAIL Trussville hours missing from Square")
		fails += 1
	## Do not invent a phone: either Square sent one or the field stays empty.
	if str(truss.get("phone", "")).strip_edges() != "" and str(truss.get("phone", "")).find("205") < 0:
		push_error("FAIL unexpected Trussville phone %s" % truss.get("phone", ""))
		fails += 1

	store.call("select", "LBKST0W834W45")
	var menu_res: Dictionary = await orders.call("fetch_menu")
	print("TRUSS MENU ok=", menu_res.get("ok"), " count=", orders.call("drinks").size(), " loc=", orders.get("menu").get("location_id", ""))
	if orders.call("drinks").is_empty():
		push_error("FAIL Trussville catalog empty")
		fails += 1
	if str(orders.get("menu").get("location_id", "")) != "LBKST0W834W45":
		push_error("FAIL Trussville menu location_id")
		fails += 1

	var drinks: Array = orders.call("drinks")
	if not drinks.is_empty() and drinks[0] is Dictionary:
		orders.call("add_cart_item", str(drinks[0].get("id", "")), {}, 1, PackedStringArray(), true)
	orders.get("cart")["name"] = "Test"
	var payload: Dictionary = orders.call("checkout_payload")
	print("CHECKOUT PAYLOAD location_id=", payload.get("location_id", ""), " items=", payload.get("items", []))
	if str(payload.get("location_id", "")) != "LBKST0W834W45":
		push_error("FAIL checkout location_id %s" % payload.get("location_id", ""))
		fails += 1

	store.call("select", "L4CK6YWGT5XQX")
	payload = orders.call("checkout_payload")
	if str(payload.get("location_id", "")) != "L4CK6YWGT5XQX":
		push_error("FAIL Irondale checkout location_id")
		fails += 1

	if fails == 0:
		print("LOCATION TEST OK")
		quit(0)
	else:
		print("LOCATION TEST FAILS ", fails)
		quit(1)
