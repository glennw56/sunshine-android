extends Node
## Weekly board (finds and baker hits), throw cookies, staff tip jar.
## Chicago wall-clock helpers remain. A pickup is one find. It does not grant a drink.

signal throw_cookies_changed(count: int)

const SAVE_PATH := "user://sunshine_save.json"
## Explore throw-cookie economy. A new save starts at 50. A rewarded ad adds 200.
const STARTING_THROW_COOKIES := 50
const AD_THROW_COOKIE_GRANT := 200
const FRESH_BATCH_START_HOUR := 9
const FRESH_BATCH_END_HOUR := 11
const FRESH_BATCH_BONUS_CAP := 3
const FRESH_BATCH_STAMP_MULT := 2

var player_name: String = "Guest"
var player_id: String = ""
var game_username: String = ""
var game_display_name: String = ""
var avatar_recipe: Dictionary = {}
var stamps: int = 0
var free_drinks_earned: int = 0
var finds_this_week: int = 0
var hits_this_week: int = 0
var throw_cookies: int = STARTING_THROW_COOKIES
var week_key: String = ""
var staff_tips: int = 0
var staff_tips_week: int = 0
var shop_device: bool = false
var active_order_id: String = ""
var last_ready_order_id: String = ""
var leaderboard: Array = []
var local_staff_tickets: Array = []
var fresh_batch_day: String = ""
var fresh_batch_bonus_used: int = 0
## Test hook: unix seconds, or -1 to use the system clock.
var debug_unix: int = -1
## Square Customers session (customer_id + phone). Empty unless Square returned them.
## session_token is the bakery-drinks login token when the API sends one (not a Square secret).
var account_mode: String = ""
var session_token: String = ""
var square_customer_id: String = ""
var square_phone: String = ""
var square_given_name: String = ""
var square_family_name: String = ""
var square_nickname: String = ""
var square_display_name: String = ""
var square_email: String = ""
## Square Loyalty from payload.loyalty on login and AccountClient.refresh().
## Explore stamps and free_drinks_earned are pickup counters, not this balance.
var loyalty_enrolled: bool = false
var loyalty_account_id: String = ""
var loyalty_points: int = 0
var loyalty_program_id: String = ""
var loyalty_known: bool = false
var previous_orders: Array = []
var open_orders: Array = []
## Last successful Square / bakery-drinks catalog. Empty until a live fetch works.
var cached_square_menu: Dictionary = {}
## Square location id chosen on this device. Empty until the customer picks a store.
var selected_location_id: String = ""
## Last successful Square Online store-location payload (hours, phone, address).
var cached_square_locations: Dictionary = {}
var blocked_names: PackedStringArray = []
## Session-only so one cookie proj_id cannot score twice.
var _counted_hit_ids: Dictionary = {}


func add_blocked_name(display_name: String) -> void:
	var key := display_name.strip_edges()
	if key == "" or blocked_names.has(key):
		return
	blocked_names.append(key)
	_save()


func _ready() -> void:
	_load()
	_roll_week_if_needed()
	_roll_fresh_batch_day_if_needed()


func now_unix() -> int:
	if debug_unix >= 0:
		return debug_unix
	return int(Time.get_unix_time_from_system())


func chicago_offset_seconds(unix: int = -1) -> int:
	if unix < 0:
		unix = now_unix()
	var year := int(Time.get_datetime_dict_from_unix_time(unix).get("year", 1970))
	# US DST: 2nd Sunday in March 02:00 CST (08:00 UTC) → 1st Sunday in Nov 02:00 CDT (07:00 UTC).
	var start := _unix_utc(year, 3, _nth_sunday_day(year, 3, 2), 8)
	var finish := _unix_utc(year, 11, _nth_sunday_day(year, 11, 1), 7)
	var hours := -5 if unix >= start and unix < finish else -6
	return hours * 3600


func chicago_datetime(unix: int = -1) -> Dictionary:
	if unix < 0:
		unix = now_unix()
	return Time.get_datetime_dict_from_unix_time(unix + chicago_offset_seconds(unix))


func chicago_day_key(unix: int = -1) -> String:
	var d := chicago_datetime(unix)
	return "%04d-%02d-%02d" % [int(d.get("year", 0)), int(d.get("month", 0)), int(d.get("day", 0))]


func is_fresh_batch_active(unix: int = -1) -> bool:
	var mode := _fresh_batch_mode()
	if mode == "force" or mode == "on" or mode == "1":
		return true
	if mode == "off" or mode == "0":
		return false
	var d := chicago_datetime(unix)
	var hour := int(d.get("hour", 0))
	return hour >= FRESH_BATCH_START_HOUR and hour < FRESH_BATCH_END_HOUR


func fresh_batch_bonus_remaining() -> int:
	return 0


func fresh_batch_hint() -> String:
	return ""


func _fresh_batch_mode() -> String:
	return str(AppConfig.fresh_batch_mode).strip_edges().to_lower()


func _unix_utc(year: int, month: int, day: int, hour: int) -> int:
	return int(Time.get_unix_time_from_datetime_dict({
		"year": year, "month": month, "day": day, "hour": hour, "minute": 0, "second": 0
	}))


func _nth_sunday_day(year: int, month: int, n: int) -> int:
	var first := Time.get_datetime_dict_from_unix_time(_unix_utc(year, month, 1, 12))
	var first_wd := int(first.get("weekday", Time.WEEKDAY_SUNDAY))
	return 1 + (Time.WEEKDAY_SUNDAY - first_wd + 7) % 7 + (n - 1) * 7


func _week_key_now() -> String:
	var now := Time.get_datetime_dict_from_system()
	# ISO-ish week bucket: year + week-of-year from unix.
	var unix := Time.get_unix_time_from_system()
	var week := int(floor((unix + 259200.0) / 604800.0)) # shift so week starts Monday-ish
	return "%04d-W%02d" % [int(now.year), week % 100]


func _roll_week_if_needed() -> void:
	var current := _week_key_now()
	if week_key != current:
		week_key = current
		finds_this_week = 0
		hits_this_week = 0
		staff_tips_week = 0
		for row in leaderboard:
			if row is Dictionary:
				row["finds"] = 0
				row["hits"] = 0
		_save()


func _roll_fresh_batch_day_if_needed() -> void:
	var key := chicago_day_key()
	if fresh_batch_day != key:
		fresh_batch_day = key
		fresh_batch_bonus_used = 0
		_save()


func add_find(amount: int = 1) -> Dictionary:
	return _apply_find(amount, amount)


func record_explore_find() -> Dictionary:
	## One weekly-board find. No stamp card and no free drink.
	var result := _apply_find(1, 0)
	result["bonus"] = false
	result["stamp_delta"] = 0
	result["fresh_batch"] = false
	result["bonus_left"] = 0
	result["free"] = false
	return result


func _apply_find(find_amount: int, _stamp_amount: int) -> Dictionary:
	_roll_week_if_needed()
	finds_this_week += find_amount
	_upsert_board(player_name, finds_this_week)
	_save()
	return {"stamps": stamps, "free": false, "finds": finds_this_week, "free_total": free_drinks_earned, "stamp_delta": 0}


func add_staff_tip(amount: int = 1) -> int:
	_roll_week_if_needed()
	staff_tips += amount
	staff_tips_week += amount
	_save()
	return staff_tips_week


func persist() -> void:
	_save()


func set_account_guest() -> void:
	account_mode = "guest"
	session_token = ""
	square_customer_id = ""
	square_phone = ""
	square_given_name = ""
	square_family_name = ""
	square_nickname = ""
	square_display_name = ""
	square_email = ""
	previous_orders = []
	open_orders = []
	_clear_loyalty()
	_save()


func clear_square_session() -> void:
	account_mode = ""
	session_token = ""
	square_customer_id = ""
	square_phone = ""
	square_given_name = ""
	square_family_name = ""
	square_nickname = ""
	square_display_name = ""
	square_email = ""
	previous_orders = []
	open_orders = []
	_clear_loyalty()
	_save()


func shows_loyalty_balance() -> bool:
	## Signed-in customers with a Square loyalty account. Guests and opted-out
	## customers stay on the join state. Never the Explore stamp card.
	return account_mode == "customer" and square_customer_id.strip_edges() != "" and loyalty_enrolled


func _clear_loyalty() -> void:
	loyalty_enrolled = false
	loyalty_account_id = ""
	loyalty_points = 0
	loyalty_program_id = ""
	loyalty_known = false


func _apply_loyalty(loyalty: Dictionary) -> void:
	loyalty_known = true
	loyalty_enrolled = bool(loyalty.get("enrolled", false))
	loyalty_account_id = str(loyalty.get("account_id", "")).strip_edges()
	loyalty_program_id = str(loyalty.get("program_id", "")).strip_edges()
	var raw_points: Variant = loyalty.get("points", 0)
	loyalty_points = 0 if raw_points == null else maxi(0, int(raw_points))


func set_square_session(payload: Dictionary) -> void:
	var customer: Variant = payload.get("customer", {})
	if not customer is Dictionary:
		return
	var cid := str(customer.get("id", "")).strip_edges()
	if cid == "":
		return
	account_mode = "customer"
	var token := ""
	for key in ["session_token", "access_token", "auth_token"]:
		token = str(payload.get(key, "")).strip_edges()
		if token != "":
			break
	if token != "":
		session_token = token
	var previous_customer := square_customer_id
	square_customer_id = cid
	var loyalty: Variant = payload.get("loyalty", null)
	if loyalty is Dictionary:
		_apply_loyalty(loyalty)
	elif previous_customer != cid:
		_clear_loyalty()
	square_phone = str(customer.get("phone", customer.get("phone_number", ""))).strip_edges()
	square_given_name = str(customer.get("given_name", "")).strip_edges()
	square_family_name = str(customer.get("family_name", "")).strip_edges()
	square_nickname = str(customer.get("nickname", "")).strip_edges()
	square_display_name = str(customer.get("display_name", "")).strip_edges()
	square_email = str(customer.get("email", customer.get("email_address", ""))).strip_edges()
	var orders: Variant = payload.get("orders", [])
	if orders is Array:
		previous_orders = orders
	var open: Variant = payload.get("open_orders", [])
	if open is Array:
		open_orders = open
	_save()


func set_previous_orders(orders: Array) -> void:
	previous_orders = orders
	_save()


func set_player_name(value: String) -> void:
	player_name = value.strip_edges()
	if player_name == "":
		player_name = "Guest"
	_upsert_board(player_name, finds_this_week)
	_save()


func set_shop_device(on: bool) -> void:
	shop_device = on
	_save()


func set_active_order_id(oid: String) -> void:
	active_order_id = oid
	_save()


func mark_order_ready_seen(oid: String) -> void:
	last_ready_order_id = oid
	_save()


func add_local_ticket(ticket: Dictionary) -> void:
	local_staff_tickets.append(ticket)
	_save()


func update_local_ticket(id: String, status: String) -> Dictionary:
	for ticket in local_staff_tickets:
		if ticket is Dictionary and str(ticket.get("id", "")) == id:
			ticket["status"] = status
			_save()
			return ticket
	return {}


func cookie_count_label() -> String:
	if throw_cookies == 1:
		return "1 cookie"
	return "%d cookies" % throw_cookies


func spend_throw_cookie() -> bool:
	if throw_cookies <= 0:
		return false
	throw_cookies -= 1
	_save()
	throw_cookies_changed.emit(throw_cookies)
	return true


func grant_ad_throw_cookies() -> int:
	throw_cookies += AD_THROW_COOKIE_GRANT
	_save()
	throw_cookies_changed.emit(throw_cookies)
	return throw_cookies


func record_baker_hit(proj_id: String = "") -> Dictionary:
	## One point for a cookie that hits another baker. Finds stay a separate count.
	_roll_week_if_needed()
	var key := proj_id.strip_edges()
	if key != "" and _counted_hit_ids.has(key):
		return {"hits": hits_this_week, "counted": false}
	if key != "":
		_counted_hit_ids[key] = true
	hits_this_week += 1
	var row := _board_row(player_name)
	row["hits"] = hits_this_week
	_save()
	return {"hits": hits_this_week, "counted": true, "finds": int(row.get("finds", 0))}


func weekly_board() -> Array:
	_roll_week_if_needed()
	var rows: Array = leaderboard.duplicate()
	rows.sort_custom(func(a, b):
		var a_score := int(a.get("finds", 0)) + int(a.get("hits", 0))
		var b_score := int(b.get("finds", 0)) + int(b.get("hits", 0))
		if a_score == b_score:
			return int(a.get("hits", 0)) > int(b.get("hits", 0))
		return a_score > b_score
	)
	return rows


func _board_row(who: String) -> Dictionary:
	for row in leaderboard:
		if row is Dictionary and str(row.get("name", "")) == who:
			row["week"] = week_key
			return row
	var row := {"name": who, "finds": 0, "hits": 0, "week": week_key}
	leaderboard.append(row)
	return row


func _upsert_board(who: String, finds: int) -> void:
	var row := _board_row(who)
	row["finds"] = finds


func _load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		player_name = str(parsed.get("player_name", player_name))
		player_id = str(parsed.get("player_id", player_id))
		game_username = str(parsed.get("game_username", game_username))
		game_display_name = str(parsed.get("game_display_name", game_display_name))
		var recipe: Variant = parsed.get("avatar_recipe", {})
		if recipe is Dictionary:
			avatar_recipe = recipe
		stamps = int(parsed.get("stamps", 0))
		free_drinks_earned = int(parsed.get("free_drinks_earned", 0))
		finds_this_week = int(parsed.get("finds_this_week", 0))
		hits_this_week = int(parsed.get("hits_this_week", 0))
		week_key = str(parsed.get("week_key", ""))
		staff_tips = int(parsed.get("staff_tips", 0))
		staff_tips_week = int(parsed.get("staff_tips_week", 0))
		shop_device = bool(parsed.get("shop_device", false))
		active_order_id = str(parsed.get("active_order_id", ""))
		last_ready_order_id = str(parsed.get("last_ready_order_id", ""))
		leaderboard = parsed.get("leaderboard", [])
		local_staff_tickets = parsed.get("local_staff_tickets", [])
		fresh_batch_day = str(parsed.get("fresh_batch_day", ""))
		fresh_batch_bonus_used = int(parsed.get("fresh_batch_bonus_used", 0))
		account_mode = str(parsed.get("account_mode", ""))
		session_token = str(parsed.get("session_token", parsed.get("access_token", "")))
		square_customer_id = str(parsed.get("square_customer_id", ""))
		square_phone = str(parsed.get("square_phone", ""))
		square_given_name = str(parsed.get("square_given_name", ""))
		square_family_name = str(parsed.get("square_family_name", ""))
		square_nickname = str(parsed.get("square_nickname", ""))
		square_display_name = str(parsed.get("square_display_name", ""))
		square_email = str(parsed.get("square_email", ""))
		if parsed.has("loyalty_points") or parsed.has("loyalty_enrolled") or parsed.has("loyalty_known"):
			loyalty_known = bool(parsed.get("loyalty_known", true))
			loyalty_enrolled = bool(parsed.get("loyalty_enrolled", false))
			loyalty_account_id = str(parsed.get("loyalty_account_id", "")).strip_edges()
			loyalty_program_id = str(parsed.get("loyalty_program_id", "")).strip_edges()
			var saved_points: Variant = parsed.get("loyalty_points", 0)
			loyalty_points = 0 if saved_points == null else maxi(0, int(saved_points))
		previous_orders = parsed.get("previous_orders", [])
		open_orders = parsed.get("open_orders", [])
		var cached_menu: Variant = parsed.get("cached_square_menu", {})
		if cached_menu is Dictionary and str(cached_menu.get("source", "")) == "square":
			var cached_drinks: Variant = cached_menu.get("drinks", [])
			if cached_drinks is Array and not (cached_drinks as Array).is_empty():
				cached_square_menu = cached_menu
		selected_location_id = str(parsed.get("selected_location_id", "")).strip_edges()
		var cached_locs: Variant = parsed.get("cached_square_locations", {})
		if cached_locs is Dictionary:
			cached_square_locations = cached_locs
		if account_mode != "customer" and account_mode != "guest":
			account_mode = "customer" if square_customer_id != "" else ""
		var blocked: Variant = parsed.get("blocked_names", [])
		if blocked is Array:
			blocked_names = PackedStringArray()
			for row in blocked:
				var who := str(row).strip_edges()
				if who != "" and not blocked_names.has(who):
					blocked_names.append(who)
		if parsed.has("throw_cookies"):
			throw_cookies = maxi(0, int(parsed.get("throw_cookies", 0)))
		else:
			throw_cookies = STARTING_THROW_COOKIES


func _save() -> void:
	var payload := {
		"player_name": player_name,
		"player_id": player_id,
		"game_username": game_username,
		"game_display_name": game_display_name,
		"avatar_recipe": avatar_recipe,
		"stamps": stamps,
		"free_drinks_earned": free_drinks_earned,
		"finds_this_week": finds_this_week,
		"hits_this_week": hits_this_week,
		"week_key": week_key,
		"staff_tips": staff_tips,
		"staff_tips_week": staff_tips_week,
		"shop_device": shop_device,
		"active_order_id": active_order_id,
		"last_ready_order_id": last_ready_order_id,
		"leaderboard": leaderboard,
		"local_staff_tickets": local_staff_tickets,
		"fresh_batch_day": fresh_batch_day,
		"fresh_batch_bonus_used": fresh_batch_bonus_used,
		"account_mode": account_mode,
		"session_token": session_token,
		"square_customer_id": square_customer_id,
		"square_phone": square_phone,
		"square_given_name": square_given_name,
		"square_family_name": square_family_name,
		"square_nickname": square_nickname,
		"square_display_name": square_display_name,
		"square_email": square_email,
		"loyalty_enrolled": loyalty_enrolled,
		"loyalty_account_id": loyalty_account_id,
		"loyalty_points": loyalty_points,
		"loyalty_program_id": loyalty_program_id,
		"loyalty_known": loyalty_known,
		"previous_orders": previous_orders,
		"open_orders": open_orders,
		"cached_square_menu": cached_square_menu,
		"selected_location_id": selected_location_id,
		"cached_square_locations": cached_square_locations,
		"blocked_names": blocked_names,
		"throw_cookies": throw_cookies,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(payload, "\t"))
