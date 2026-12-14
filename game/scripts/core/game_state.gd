extends Node
## Everything that is saved: the player, the vehicle, inventory, NPC memory,
## quests, flags, clock. Other systems read and change it through here and
## listen to `changed`.

signal changed(what: String)
signal item_changed(id: String, count: int, delta: int)
signal toast(text: String)
signal clock_tick(minute: int)

const SAVE_VERSION := 1
const DAY_START := 6 * 60
const NIGHT_START := 21 * 60
const KM_REQUIRED := [0, 50, 50, 50, 70, 60, 70, 70]

# --- identity --------------------------------------------------------------
var real_name := "戚许"
var nick := "戚许"
var player_id := "8866620010608"
var gender := "女"
var age := 24
var job := ""                    # "junk" after the junkyard work card

# --- clock & road ----------------------------------------------------------
var day := 1
var minute := 9 * 60 + 30        # minutes since 00:00 of the current day
var km_today := 0.0
var km_total := 0.0
var phase := "drive"             # drive | night | station | dungeon | title

# --- stats (base values; titles add on top) ---------------------------------
var health := 69.0
var fatigue := 9.0
var str_base := 21.0
var con_base := 26.0
var agi_base := 25.0
var coins := 0.0

var titles: Array = []
var title := ""                  # equipped title id

# --- things ------------------------------------------------------------------
var inv := {}                    # item id -> count
var bag_slots := 10
var weapons_owned: Array = []
var weapon := ""                 # equipped weapon id ("" = fists)
var weapon_lv := {}              # weapon id -> +level
var vehicle := {"body": "", "look": "blue", "parts": [], "charge": 100.0, "battery_slots": 1}
var outfit := "sport"

# --- world memory ------------------------------------------------------------
var flags := {}
var npc := {}                    # id -> {favor, met, blocked, mem:{}, log:[]}
var quests := {}                 # id -> {state: "active"/"done", done: [objective ids]}
var fired := {}                  # trigger ids already fired
var friends: Array = []
var groups: Array = []


func _ready() -> void:
	pass


# ---------------------------------------------------------------------------
# clock
# ---------------------------------------------------------------------------

func hour() -> float:
	return minute / 60.0


func clock_text() -> String:
	var m := posmod(minute, 24 * 60)
	return "%02d:%02d" % [m / 60, m % 60]


func advance_minutes(m: float) -> void:
	var before := minute
	_minute_acc += m
	var whole := int(_minute_acc)
	if whole > 0:
		_minute_acc -= whole
		minute += whole
		if minute / 10 != before / 10:
			clock_tick.emit(minute)


var _minute_acc := 0.0


func km_required() -> float:
	return float(KM_REQUIRED[clampi(day, 0, KM_REQUIRED.size() - 1)])


## Can today's distance still be made? extra_min = time about to be spent.
## {need: km still to go, hours_need: driving hours that takes at the
## vehicle's cruising pace, hours_left: until the 21:00 stop, ok: bool}
func km_forecast(extra_min := 0.0) -> Dictionary:
	var need := maxf(0.0, km_required() - km_today)
	var pace := maxf(1.0, vehicle_speed() * RoadWorld.ROAD_FACTOR)
	var hours_need := need / pace
	var hours_left := maxf(0.0, (NIGHT_START - minute - extra_min) / 60.0)
	return {"need": need, "hours_need": hours_need, "hours_left": hours_left, "ok": hours_need <= hours_left}


# ---------------------------------------------------------------------------
# stats
# ---------------------------------------------------------------------------

func title_bonus(stat: String) -> float:
	if title == "" or not DB.titles.has(title):
		return 0.0
	var t: Dictionary = DB.titles[title]
	if t.get("vs", "") != "":
		return 0.0
	return float(t.get("bonus", {}).get(stat, 0))


func stat(s: String) -> float:
	match s:
		"health": return health
		"fatigue": return fatigue
		"str": return str_base + title_bonus("str")
		"con": return con_base + title_bonus("con")
		"agi": return agi_base + title_bonus("agi")
		"coins": return coins
		"km": return km_today
		"km_total": return km_total
		"power": return float(combat_power())
	return 0.0


## Matches the novel's panels of days 1, 2 and 5.
func combat_power() -> int:
	var avg := (stat("str") + stat("con") + stat("agi")) / 3.0
	return int(round(2.0 * avg - 13.0 + (health - 70.0) * 0.1))


func stat_add(s: String, d: float, quiet := false) -> void:
	if s == "health" and d < 0.0 and flags.get("dev_god", false):
		return
	match s:
		"health": health = clampf(health + d, 0.0, 100.0)
		"fatigue": fatigue = clampf(fatigue + d, 0.0, 100.0)
		"str": str_base += d
		"con": con_base += d
		"agi": agi_base += d
		"coins": coins = maxf(0.0, snappedf(coins + d, 0.01))
		_:
			push_warning("unknown stat " + s)
			return
	if not quiet and absf(d) >= 0.999:
		var names := {"health": "健康值", "fatigue": "疲劳值", "str": "力量", "con": "体能", "agi": "敏捷", "coins": "求生币"}
		toast.emit("%s %s%s" % [names.get(s, s), "+" if d > 0 else "", DB._num(d)])
	changed.emit("stats")


func can_drive() -> bool:
	return health >= 10.0 and fatigue <= 90.0


# ---------------------------------------------------------------------------
# inventory
# ---------------------------------------------------------------------------

func count(id: String) -> int:
	if id == "coins":
		return int(coins)
	return int(inv.get(id, 0))


func has(id: String, n: int = 1) -> bool:
	if id == "coins":
		return coins >= n
	if DB.weapons.has(id) and weapons_owned.has(id):
		return true
	return count(id) >= n


func give(id: String, n: int = 1, quiet := false) -> void:
	if n <= 0:
		return
	if id == "coins":
		stat_add("coins", n, quiet)
		return
	if DB.weapons.has(id) and not DB.items.has(id):
		if not weapons_owned.has(id):
			weapons_owned.append(id)
			if weapon == "":
				weapon = id
		if not quiet:
			toast.emit("获得 %s" % DB.item_name(id))
		changed.emit("weapons")
		return
	inv[id] = count(id) + n
	item_changed.emit(id, inv[id], n)
	if not quiet:
		toast.emit("获得 %s×%d" % [DB.item_name(id), n])
	changed.emit("inv")


func take(id: String, n: int = 1, quiet := false) -> bool:
	if id == "coins":
		if coins < n:
			return false
		stat_add("coins", -n, quiet)
		return true
	if DB.weapons.has(id) and not DB.items.has(id):
		weapons_owned.erase(id)
		if weapon == id:
			weapon = weapons_owned[0] if weapons_owned.size() > 0 else ""
		changed.emit("weapons")
		return true
	var c := count(id)
	if c < n:
		return false
	if c == n:
		inv.erase(id)
	else:
		inv[id] = c - n
	item_changed.emit(id, c - n, -n)
	if not quiet:
		toast.emit("失去 %s×%d" % [DB.item_name(id), n])
	changed.emit("inv")
	return true


func has_all(d: Dictionary) -> bool:
	for k in d:
		if not has(k, int(d[k])):
			return false
	return true


func take_all(d: Dictionary, quiet := false) -> bool:
	if not has_all(d):
		return false
	for k in d:
		take(k, int(d[k]), quiet)
	return true


func give_all(d: Dictionary, quiet := false) -> void:
	for k in d:
		give(k, int(d[k]), quiet)


func used_slots() -> int:
	return inv.size()


func asset_value() -> float:
	var v := coins * 10.0
	for k in inv:
		v += DB.item_value(k) * int(inv[k])
	for w in weapons_owned:
		v += DB.item_value(w)
	return v


# ---------------------------------------------------------------------------
# titles
# ---------------------------------------------------------------------------

func add_title(id: String) -> void:
	if titles.has(id):
		return
	titles.append(id)
	if title == "":
		title = id
	changed.emit("titles")


func equip_title(id: String) -> void:
	if titles.has(id):
		title = id
		changed.emit("stats")


func title_name(id: String = "") -> String:
	if id == "":
		id = title
	if id == "":
		return ""
	return "〖%s〗" % DB.titles.get(id, {}).get("name", id)


# ---------------------------------------------------------------------------
# NPC memory
# ---------------------------------------------------------------------------

func npc_state(id: String) -> Dictionary:
	if not npc.has(id):
		npc[id] = {"favor": int(DB.npc(id).get("favor0", 0)), "met": false, "blocked": false, "mem": {}, "log": []}
	return npc[id]


func mem(id: String, key: String) -> Variant:
	return npc_state(id)["mem"].get(key, null)


func set_mem(id: String, key: String, v: Variant) -> void:
	var st := npc_state(id)
	st["mem"][key] = v
	if key == "blocked":
		st["blocked"] = bool(v)
	changed.emit("npc")


func npc_log(id: String, text: String) -> void:
	var st := npc_state(id)
	st["met"] = true
	st["log"].append("第%d天 %s" % [day, text])
	changed.emit("npc")


func favor_add(id: String, d: int) -> void:
	var st := npc_state(id)
	st["favor"] = int(st["favor"]) + d
	changed.emit("npc")


func is_blocked(id: String) -> bool:
	return bool(npc_state(id).get("blocked", false))


func add_friend(id: String) -> void:
	if not friends.has(id):
		friends.append(id)
		npc_state(id)["met"] = true
		changed.emit("friends")


# ---------------------------------------------------------------------------
# vehicle
# ---------------------------------------------------------------------------

func body_data() -> Dictionary:
	return DB.vehicles.get("bodies", {}).get(vehicle["body"], {})


func vehicle_speed() -> float:
	return float(body_data().get("speed", 50))


func vehicle_name() -> String:
	var b := body_data()
	var n: String = b.get("name", "")
	if vehicle.get("look", "") == "pink":
		n = b.get("name_pink", n)
	return n


func has_part(p: String) -> bool:
	return vehicle["parts"].has(p)


func add_part(p: String) -> void:
	if not vehicle["parts"].has(p):
		vehicle["parts"].append(p)
		changed.emit("vehicle")


func set_body(b: String) -> void:
	vehicle["body"] = b
	vehicle["charge"] = 100.0
	changed.emit("vehicle")


# ---------------------------------------------------------------------------
# quests
# ---------------------------------------------------------------------------

func quest_start(id: String) -> void:
	if not quests.has(id):
		quests[id] = {"state": "active", "done": []}
		changed.emit("quests")


func quest_objective(id: String, obj: String) -> void:
	quest_start(id)
	var q: Dictionary = quests[id]
	if not q["done"].has(obj):
		q["done"].append(obj)
	var data: Dictionary = DB.quest_by_id.get(id, {})
	var all_done := true
	for o in data.get("objectives", []):
		if not q["done"].has(o["id"]) and not o.get("optional", false):
			all_done = false
	if all_done and q["state"] != "done":
		q["state"] = "done"
		toast.emit("任务完成：" + data.get("title", id))
		if data.has("on_done"):
			Story.run.call_deferred(data["on_done"])
	changed.emit("quests")


func quest_done(id: String) -> bool:
	return quests.has(id) and quests[id]["state"] == "done"


# ---------------------------------------------------------------------------
# save / load
# ---------------------------------------------------------------------------

const _SAVED := ["real_name", "nick", "player_id", "job", "day", "minute", "km_today", "km_total",
		"health", "fatigue", "str_base", "con_base", "agi_base", "coins", "titles", "title", "inv",
		"bag_slots", "weapons_owned", "weapon", "weapon_lv", "vehicle", "outfit", "flags", "npc",
		"quests", "fired", "friends", "groups"]


func to_dict() -> Dictionary:
	var d := {"version": SAVE_VERSION}
	for k in _SAVED:
		d[k] = get(k)
	d["chat"] = Chat.to_dict()
	return d


func from_dict(d: Dictionary) -> void:
	for k in _SAVED:
		if d.has(k):
			var v: Variant = d[k]
			if typeof(get(k)) == TYPE_INT and typeof(v) == TYPE_FLOAT:
				v = int(v)
			set(k, v)
	# JSON turns int dict values into floats; inventory counts are ints
	for k in inv:
		inv[k] = int(inv[k])
	if d.has("chat"):
		Chat.from_dict(d["chat"])
	changed.emit("all")


func save_game(slot := "auto") -> void:
	var f := FileAccess.open("user://save_%s.json" % slot, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict()))


func has_save(slot := "auto") -> bool:
	return FileAccess.file_exists("user://save_%s.json" % slot)


func load_game(slot := "auto") -> bool:
	var p := "user://save_%s.json" % slot
	if not FileAccess.file_exists(p):
		return false
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(p)) != OK:
		return false
	from_dict(j.data)
	return true


func new_game() -> void:
	var fresh: Node = get_script().new()
	for k in _SAVED:
		set(k, fresh.get(k))
	fresh.free()
	Chat.clear()
	changed.emit("all")
