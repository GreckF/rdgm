extends Node
## Static game data, loaded from res://data/*.json (see design/GDD.md §6).

var items := {}
var weapons := {}
var vehicles := {}
var titles := {}
var npcs := {}
var quests: Array = []
var quest_by_id := {}
var days := {}            # int -> day dict
var common := {}          # scenes shared by every day
var road_events := {}
var chat_ambient := {}
var shops := {}
var dungeons := {}
var recipes := {}
var panel_comments := {}
var monsters := {}
var stations := {}
var staging := {}         # scene id -> {pre: [...], post: [...]} (data/story/staging.json)


func _ready() -> void:
	reload()


func reload() -> void:
	items = _load("res://data/items.json", {})
	weapons = _load("res://data/weapons.json", {})
	staging = _load("res://data/story/staging.json", {}).get("scenes", {})
	vehicles = _load("res://data/vehicles.json", {})
	titles = _load("res://data/titles.json", {})
	npcs = _load("res://data/npcs.json", {})
	quests = _load("res://data/quests.json", [])
	road_events = _load("res://data/road_events.json", {})
	chat_ambient = _load("res://data/chat_ambient.json", {})
	shops = _load("res://data/shops.json", {})
	recipes = _load("res://data/recipes.json", {})
	panel_comments = _load("res://data/panel_comments.json", {})
	monsters = _load("res://data/monsters.json", {})
	stations = _load("res://data/stations.json", {})
	common = _load("res://data/story/common.json", {})
	quest_by_id.clear()
	for q in quests:
		quest_by_id[q["id"]] = q
	days.clear()
	for d in range(1, 8):
		var p := "res://data/story/day%d.json" % d
		if FileAccess.file_exists(p):
			days[d] = _load(p, {})
	dungeons.clear()
	var dir := DirAccess.open("res://data/dungeons")
	if dir:
		for f in dir.get_files():
			if f.ends_with(".json"):
				var dj: Dictionary = _load("res://data/dungeons/" + f, {})
				if dj.has("id"):
					dungeons[dj["id"]] = dj


func _load(path: String, fallback: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var text := FileAccess.get_file_as_string(path)
	var j := JSON.new()
	if j.parse(text) != OK:
		push_error("%s:%d %s" % [path, j.get_error_line(), j.get_error_message()])
		return fallback
	return j.data


func item(id: String) -> Dictionary:
	return items.get(id, {"name": id, "kind": "misc", "value": 1.0})


func item_name(id: String) -> String:
	if items.has(id):
		return items[id].get("name", id)
	if weapons.has(id):
		return weapons[id].get("name", id)
	return id


func item_value(id: String) -> float:
	if items.has(id):
		return float(items[id].get("value", 1.0))
	if weapons.has(id):
		return float(weapons[id].get("value", 10.0))
	return 1.0


func npc(id: String) -> Dictionary:
	return npcs.get(id, {"name": id, "kind": "player"})


func npc_name(id: String) -> String:
	if id == "me":
		return GS.nick
	return npc(id).get("name", id)


func scene(id: String) -> Array:
	var d: Dictionary = days.get(GS.day, {})
	var sc: Dictionary = d.get("scenes", {})
	if sc.has(id):
		return sc[id]
	for k in days:
		var s2: Dictionary = days[k].get("scenes", {})
		if s2.has(id):
			return s2[id]
	return common.get("scenes", {}).get(id, [])


func day_info(d: int) -> Dictionary:
	return days.get(d, {})


## "a×2、b×1" from {a: 2, b: 1}
func items_text(d: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in d:
		parts.append("%s×%s" % [item_name(k), _num(d[k])])
	return "、".join(parts)


func _num(v: Variant) -> String:
	var f := float(v)
	return str(int(f)) if is_equal_approx(f, roundf(f)) else str(snappedf(f, 0.01))
