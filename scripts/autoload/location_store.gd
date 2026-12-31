extends Node
## Device-remembered bakery location. Hours, phone, and live address come from
## Square Online store-location JSON (same public catalog host as the menu).
## Never invent hours or a phone number when Square omits them.

signal location_changed(location_id: String)
signal locations_updated

const IRONDALE_ID := "L4CK6YWGT5XQX"
const TRUSSVILLE_ID := "LBKST0W834W45"
const DEFAULT_ID := IRONDALE_ID
const HTTP_TIMEOUT := 10.0
const CLIENT_UA := "SunshineBakery/0.1.116"
const DAY_ORDER: PackedStringArray = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
const DAY_LABELS := {
	"MON": "Monday",
	"TUE": "Tuesday",
	"WED": "Wednesday",
	"THU": "Thursday",
	"FRI": "Friday",
	"SAT": "Saturday",
	"SUN": "Sunday",
}

## Known Square location ids and street addresses from the merchant.
## Hours / phone stay empty until Square returns them.
const KNOWN: Array[Dictionary] = [
	{
		"id": IRONDALE_ID,
		"short_name": "Irondale",
		"display_name": "Sunshine's Bakery Irondale",
		"street": "2231 1st Ave S",
		"city": "Irondale",
		"region": "AL",
		"postal_code": "35210",
	},
	{
		"id": TRUSSVILLE_ID,
		"short_name": "Trussville",
		"display_name": "Sunshine's Bakery Trussville",
		"street": "101 Beech St Ste 103",
		"city": "Trussville",
		"region": "AL",
		"postal_code": "35173",
	},
]

var selected_id: String = ""
var continue_to_order: bool = false
var live: Dictionary = {}
var last_error: String = ""
var fetching: bool = false
var _fetch_seq: int = 0


func _ready() -> void:
	selected_id = _normalize_id(GameSave.selected_location_id)
	_seed_known()
	_apply_cached_live()
	call_deferred("refresh_from_square")


func known_locations() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in KNOWN:
		out.append(row.duplicate(true))
	return out


func has_selection() -> bool:
	return _normalize_id(selected_id) != ""


func selected_or_default() -> String:
	var nid := _normalize_id(selected_id)
	return nid if nid != "" else DEFAULT_ID


func select(location_id: String, persist_choice: bool = true) -> void:
	var nid := _normalize_id(location_id)
	if nid == "":
		return
	var changed := nid != selected_id
	selected_id = nid
	if persist_choice:
		GameSave.selected_location_id = nid
		GameSave.persist()
	_sync_app_config_address()
	if changed:
		if OrderClient:
			OrderClient.on_location_changed()
		location_changed.emit(nid)


func current() -> Dictionary:
	return info_for(selected_or_default())


func info_for(location_id: String) -> Dictionary:
	var nid := _normalize_id(location_id)
	if nid == "":
		nid = DEFAULT_ID
	var base := _known_row(nid)
	var live_row: Variant = live.get(nid, {})
	if live_row is Dictionary and not live_row.is_empty():
		for key in live_row.keys():
			base[key] = live_row[key]
	base["id"] = nid
	base["address_line"] = format_address(base)
	base["maps_url"] = maps_url(base)
	base["hours_lines"] = hours_lines(base)
	base["hours_text"] = "\n".join(base["hours_lines"])
	base["phone"] = str(base.get("phone", "")).strip_edges()
	return base


func short_name(location_id: String = "") -> String:
	var row := info_for(location_id if location_id != "" else selected_or_default())
	return str(row.get("short_name", "Irondale"))


func display_name(location_id: String = "") -> String:
	var row := info_for(location_id if location_id != "" else selected_or_default())
	return str(row.get("display_name", "Sunshine's Bakery"))


func address_line(location_id: String = "") -> String:
	return str(info_for(location_id if location_id != "" else selected_or_default()).get("address_line", ""))


func maps_url(row: Dictionary = {}) -> String:
	var info: Dictionary = row if not row.is_empty() else current()
	var lat := str(info.get("latitude", "")).strip_edges()
	var lon := str(info.get("longitude", "")).strip_edges()
	if lat != "" and lon != "" and lat != "0" and lon != "0":
		return "https://maps.google.com/?q=%s,%s" % [lat.uri_encode(), lon.uri_encode()]
	var addr := format_address(info)
	if addr == "":
		return ""
	return "https://maps.google.com/?q=%s" % addr.uri_encode()


func format_address(row: Dictionary) -> String:
	var street := str(row.get("street", "")).strip_edges()
	var street2 := str(row.get("street2", "")).strip_edges()
	var city := str(row.get("city", "")).strip_edges()
	var region := str(row.get("region", row.get("region_code", ""))).strip_edges()
	var postal := str(row.get("postal_code", "")).strip_edges()
	if postal.find("-") > 0:
		postal = postal.split("-")[0]
	var line := street
	if street2 != "":
		line = (line + " " + street2).strip_edges()
	var city_line := city
	if region != "":
		city_line = (city_line + " " + region).strip_edges()
	if postal != "":
		city_line = (city_line + " " + postal).strip_edges()
	if line != "" and city_line != "":
		return "%s, %s" % [line, city_line]
	return line if line != "" else city_line


func hours_lines(row: Dictionary) -> PackedStringArray:
	var hours: Variant = row.get("hours", {})
	if not hours is Dictionary or hours.is_empty():
		return PackedStringArray()
	var lines := PackedStringArray()
	var any := false
	for day in DAY_ORDER:
		var label := str(DAY_LABELS.get(day, day))
		var windows: Variant = hours.get(day, [])
		if not windows is Array or windows.is_empty():
			lines.append("%s: Closed" % label)
			continue
		var bits := PackedStringArray()
		for window in windows:
			if not window is Dictionary:
				continue
			var open_t := _fmt_clock(str(window.get("open", "")))
			var close_t := _fmt_clock(str(window.get("close", "")))
			if open_t == "" or close_t == "":
				continue
			bits.append("%s–%s" % [open_t, close_t])
		if bits.is_empty():
			lines.append("%s: Closed" % label)
		else:
			any = true
			lines.append("%s: %s" % [label, ", ".join(bits)])
	if not any:
		return PackedStringArray()
	return lines


func hours_status_text(location_id: String = "") -> String:
	var row := info_for(location_id if location_id != "" else selected_or_default())
	var lines: PackedStringArray = row.get("hours_lines", PackedStringArray())
	if lines.is_empty():
		if fetching:
			return "Loading hours from Square…"
		return "Hours unavailable from Square right now."
	return "\n".join(lines)


func refresh_from_square() -> Dictionary:
	if fetching:
		var waited := 0.0
		while fetching and is_inside_tree() and waited < 12.0:
			await get_tree().process_frame
			waited += get_process_delta_time()
		return {"ok": last_error == "", "error": last_error}
	fetching = true
	_fetch_seq += 1
	var seq := _fetch_seq
	last_error = ""
	locations_updated.emit()
	var url := AppConfig.square_store_locations()
	var result := await _get_json(url)
	if seq != _fetch_seq:
		return {"ok": false, "error": "stale"}
	fetching = false
	if not result.get("ok", false) or not (result.get("data") is Dictionary):
		last_error = str(result.get("error", "Square locations unavailable."))
		locations_updated.emit()
		return {"ok": false, "error": last_error}
	var payload: Dictionary = result["data"]
	var rows: Variant = payload.get("data", [])
	if not rows is Array:
		last_error = "Square locations payload was empty."
		locations_updated.emit()
		return {"ok": false, "error": last_error}
	var seen := {}
	for entry in rows:
		if not entry is Dictionary:
			continue
		var parsed := _parse_square_location(entry)
		var lid := str(parsed.get("id", ""))
		if lid == "":
			continue
		live[lid] = parsed
		seen[lid] = true
	## Detail endpoint fills hours if the list omitted a store.
	for known in KNOWN:
		var kid := str(known.get("id", ""))
		if kid == "" or seen.has(kid):
			continue
		var detail := await _get_json(AppConfig.square_store_location(kid))
		if detail.get("ok", false) and detail.get("data") is Dictionary:
			var data: Variant = detail["data"].get("data", detail["data"])
			if data is Dictionary:
				live[kid] = _parse_square_location(data)
	_cache_live()
	_sync_app_config_address()
	last_error = ""
	locations_updated.emit()
	return {"ok": true}


func _seed_known() -> void:
	for row in KNOWN:
		var nid := str(row.get("id", ""))
		if nid == "":
			continue
		if not live.has(nid):
			live[nid] = row.duplicate(true)


func _apply_cached_live() -> void:
	var cached: Variant = GameSave.cached_square_locations
	if not cached is Dictionary:
		return
	for key in cached.keys():
		var row: Variant = cached[key]
		if row is Dictionary and _normalize_id(str(key)) != "":
			live[str(key)] = row
	_sync_app_config_address()


func _cache_live() -> void:
	GameSave.cached_square_locations = live.duplicate(true)
	GameSave.persist()


func _sync_app_config_address() -> void:
	if AppConfig:
		AppConfig.bakery_address = address_line()


func _known_row(location_id: String) -> Dictionary:
	for row in KNOWN:
		if str(row.get("id", "")) == location_id:
			return row.duplicate(true)
	return {
		"id": location_id,
		"short_name": location_id,
		"display_name": "Sunshine's Bakery",
		"street": "",
		"city": "",
		"region": "AL",
		"postal_code": "",
	}


func _normalize_id(raw: String) -> String:
	var nid := raw.strip_edges()
	for row in KNOWN:
		if str(row.get("id", "")) == nid:
			return nid
	return ""


func _parse_square_location(entry: Dictionary) -> Dictionary:
	var lid := str(entry.get("id", entry.get("square_id", ""))).strip_edges()
	var known := _known_row(lid)
	var out := known.duplicate(true)
	out["id"] = lid
	var display := str(entry.get("display_name", entry.get("nickname", ""))).strip_edges()
	if display != "":
		out["display_name"] = display
	if display.to_lower().find("trussville") >= 0:
		out["short_name"] = "Trussville"
	elif display.to_lower().find("irondale") >= 0:
		out["short_name"] = "Irondale"
	var addr_wrap: Variant = entry.get("address", {})
	var addr: Dictionary = {}
	if addr_wrap is Dictionary:
		var inner: Variant = addr_wrap.get("data", addr_wrap)
		if inner is Dictionary:
			addr = inner
	if not addr.is_empty():
		var addr_map := {
			"street": "street",
			"street2": "street2",
			"city": "city",
			"region_code": "region",
			"postal_code": "postal_code",
			"phone": "phone",
			"email": "email",
			"latitude": "latitude",
			"longitude": "longitude",
		}
		for src_key in addr_map.keys():
			if addr.has(src_key) and addr.get(src_key) != null:
				out[str(addr_map[src_key])] = addr.get(src_key)
	var hours := _hours_from_square(entry)
	if not hours.is_empty():
		out["hours"] = hours
		out["hours_source"] = "square"
	out["pickup_enabled"] = bool(entry.get("pickup_enabled", true))
	return out


func _hours_from_square(entry: Dictionary) -> Dictionary:
	## Prefer Square location business hours, then Square Online pickup hours.
	var from_biz := _hours_from_business(entry.get("square_business_hours", null))
	if not from_biz.is_empty():
		return from_biz
	return _hours_from_pickup(entry.get("pickup_hours", {}))


func _hours_from_business(raw: Variant) -> Dictionary:
	var blob: Variant = raw
	if raw is String:
		var text := str(raw).strip_edges()
		if text == "":
			return {}
		blob = JSON.parse_string(text)
	if not blob is Dictionary:
		return {}
	var periods: Variant = blob.get("periods", [])
	if not periods is Array or periods.is_empty():
		return {}
	var hours := {}
	for day in DAY_ORDER:
		hours[day] = []
	for period in periods:
		if not period is Dictionary:
			continue
		var day := str(period.get("day_of_week", "")).strip_edges().to_upper()
		if day.length() > 3:
			day = day.substr(0, 3)
		if not hours.has(day):
			continue
		var open_t := str(period.get("start_local_time", "")).strip_edges()
		var close_t := str(period.get("end_local_time", "")).strip_edges()
		if open_t == "" or close_t == "":
			continue
		(hours[day] as Array).append({"open": open_t, "close": close_t})
	return hours


func _hours_from_pickup(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.is_empty():
		return {}
	var hours := {}
	var any := false
	for day in DAY_ORDER:
		var windows: Variant = raw.get(day, [])
		var cleaned: Array = []
		if windows is Array:
			for window in windows:
				if window is Dictionary:
					cleaned.append({
						"open": str(window.get("open", "")),
						"close": str(window.get("close", "")),
					})
					any = true
		hours[day] = cleaned
	return hours if any else {}


func _fmt_clock(raw: String) -> String:
	var text := raw.strip_edges()
	if text == "":
		return ""
	var parts := text.split(":")
	if parts.size() < 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return text
	var hour := int(parts[0])
	var minute := int(parts[1])
	var suffix := "AM"
	if hour >= 12:
		suffix = "PM"
	var h12 := hour % 12
	if h12 == 0:
		h12 = 12
	if minute == 0:
		return "%d:00 %s" % [h12, suffix]
	return "%d:%02d %s" % [h12, minute, suffix]


func _get_json(url: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = HTTP_TIMEOUT
	http.use_threads = false
	add_child(http)
	var headers := PackedStringArray([
		"Accept: application/json",
		"Referer: https://www.sunshinebakeshop.com/",
		"User-Agent: %s" % CLIENT_UA,
	])
	var err := http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": "Could not start Square location request (%s)" % err}
	var completed: Array = await http.request_completed
	http.queue_free()
	var result: int = completed[0]
	var code: int = completed[1]
	var body: PackedByteArray = completed[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Network error %s" % result, "code": code}
	if code < 200 or code >= 300:
		return {"ok": false, "error": "HTTP %d" % code, "code": code}
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not parsed is Dictionary:
		return {"ok": false, "error": "Bad JSON from Square locations", "code": code}
	return {"ok": true, "code": code, "data": parsed}
