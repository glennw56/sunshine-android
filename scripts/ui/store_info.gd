extends Control
## Store picker + address / maps / Square hours for Irondale and Trussville.

const BakeryTheme := preload("res://scripts/ui/bakery_theme.gd")

var _from_order: bool = false
var _status: Label
var _cards: VBoxContainer
var _continue: Button
var _retry: Button


func _ready() -> void:
	BakeryTheme.apply(self)
	_from_order = LocationStore.continue_to_order
	_build()
	LocationStore.locations_updated.connect(_refresh)
	LocationStore.location_changed.connect(func(_id: String): _refresh())
	_refresh()
	if LocationStore.last_error != "" or LocationStore.live.is_empty():
		await LocationStore.refresh_from_square()
		if is_inside_tree():
			_refresh()
	elif not LocationStore.fetching:
		LocationStore.refresh_from_square()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = BakeryTheme.CREAM
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var wash := ColorRect.new()
	wash.color = Color(BakeryTheme.BLUSH, 0.42)
	wash.set_anchors_preset(Control.PRESET_TOP_WIDE)
	wash.offset_bottom = 120
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)

	var safe := MarginContainer.new()
	safe.set_anchors_preset(Control.PRESET_FULL_RECT)
	safe.add_theme_constant_override("margin_left", 20)
	safe.add_theme_constant_override("margin_top", 16)
	safe.add_theme_constant_override("margin_right", 20)
	safe.add_theme_constant_override("margin_bottom", 16)
	add_child(safe)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	safe.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)
	var back := Button.new()
	back.text = "Back"
	back.theme_type_variation = "SecondaryButton"
	back.custom_minimum_size = Vector2(120, 64)
	back.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BUTTON)
	back.pressed.connect(_on_back)
	header.add_child(back)
	var title := Label.new()
	title.text = "Store"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", BakeryTheme.SIZE_HERO)
	title.add_theme_color_override("font_color", BakeryTheme.WINE)
	header.add_child(title)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(120, 64)
	header.add_child(spacer)

	var hint := Label.new()
	hint.text = "Choose Irondale or Trussville. This phone remembers your store."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BODY)
	hint.add_theme_color_override("font_color", BakeryTheme.INK)
	col.add_child(hint)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BODY)
	_status.add_theme_color_override("font_color", BakeryTheme.MUTED)
	col.add_child(_status)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_cards = VBoxContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override("separation", 16)
	scroll.add_child(_cards)

	_retry = Button.new()
	_retry.text = "Retry Square hours"
	_retry.theme_type_variation = "SecondaryButton"
	_retry.custom_minimum_size = Vector2(0, 68)
	_retry.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BUTTON)
	_retry.pressed.connect(_on_retry)
	col.add_child(_retry)

	_continue = Button.new()
	_continue.text = "Order from this store"
	_continue.custom_minimum_size = Vector2(0, 76)
	_continue.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BUTTON)
	_continue.pressed.connect(_on_continue)
	col.add_child(_continue)


func _refresh() -> void:
	if not is_instance_valid(_cards):
		return
	for child in _cards.get_children():
		child.queue_free()
	if LocationStore.fetching:
		_status.text = "Loading Square store hours…"
	elif LocationStore.last_error != "":
		_status.text = "Could not refresh Square hours. Addresses still show. Retry to load hours."
	else:
		_status.text = "Hours and phone come from Square when Square publishes them."
	_retry.visible = LocationStore.last_error != "" or LocationStore.hours_status_text() == "Hours unavailable from Square right now."
	for known in LocationStore.known_locations():
		_cards.add_child(_location_card(str(known.get("id", ""))))
	var picked: bool = LocationStore.has_selection()
	_continue.disabled = not picked
	if _from_order:
		_continue.text = "Order from this store" if picked else "Pick a store to order"
		_continue.visible = true
	else:
		_continue.text = "Order from this store"
		_continue.visible = picked


func _location_card(location_id: String) -> PanelContainer:
	var info: Dictionary = LocationStore.info_for(location_id)
	var selected: bool = LocationStore.selected_id == location_id
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", BakeryTheme.kiosk_row_hover() if selected else BakeryTheme.kiosk_row_style())
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var name := Label.new()
	name.text = str(info.get("short_name", location_id))
	if selected:
		name.text += " · selected"
	name.add_theme_font_size_override("font_size", BakeryTheme.SIZE_TITLE)
	name.add_theme_color_override("font_color", BakeryTheme.WINE)
	col.add_child(name)

	var addr := Label.new()
	addr.text = str(info.get("address_line", ""))
	addr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	addr.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BODY)
	addr.add_theme_color_override("font_color", BakeryTheme.INK)
	col.add_child(addr)

	var hours := Label.new()
	hours.text = LocationStore.hours_status_text(location_id)
	hours.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hours.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BODY)
	hours.add_theme_color_override("font_color", BakeryTheme.INK)
	col.add_child(hours)

	var phone := str(info.get("phone", "")).strip_edges()
	if phone != "":
		var phone_lbl := Label.new()
		phone_lbl.text = phone
		phone_lbl.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BODY)
		phone_lbl.add_theme_color_override("font_color", BakeryTheme.INK)
		col.add_child(phone_lbl)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)

	var pick := Button.new()
	pick.text = "Selected" if selected else "Choose this store"
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.custom_minimum_size = Vector2(0, 68)
	pick.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BUTTON)
	pick.disabled = selected
	var captured := location_id
	pick.pressed.connect(func(): _choose(captured))
	row.add_child(pick)

	var maps := Button.new()
	maps.text = "Map"
	maps.theme_type_variation = "SecondaryButton"
	maps.custom_minimum_size = Vector2(140, 68)
	maps.add_theme_font_size_override("font_size", BakeryTheme.SIZE_BUTTON)
	var maps_url := str(info.get("maps_url", ""))
	maps.disabled = maps_url == ""
	maps.pressed.connect(func():
		if maps_url != "":
			OS.shell_open(maps_url)
	)
	row.add_child(maps)
	return panel


func _choose(location_id: String) -> void:
	LocationStore.select(location_id)
	_refresh()
	if _from_order:
		_on_continue()


func _on_continue() -> void:
	if not LocationStore.has_selection():
		NoticeService.info("Pick Irondale or Trussville first.")
		return
	LocationStore.continue_to_order = false
	AppConfig.go("res://scenes/order/order.tscn")


func _on_back() -> void:
	LocationStore.continue_to_order = false
	AppConfig.go("res://scenes/main_menu.tscn")


func _on_retry() -> void:
	_status.text = "Loading Square store hours…"
	await LocationStore.refresh_from_square()
	if is_inside_tree():
		_refresh()
