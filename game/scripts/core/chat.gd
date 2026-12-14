extends Node
## The light screen's social side: the zone hall (公屏), trade listings,
## private chats, the small group, trade offers and the ambient chatter.

signal message(ch: String, msg: Dictionary)
signal offers_changed
signal listings_changed
signal unread_changed

const MAX_KEEP := 200

var channels := {"hall": [], "group": [], "sys": []}
var pms := {}            # npc id -> [msg]
var unread := {"hall": 0, "group": 0, "pm": 0, "trade": 0}
var pm_unread := {}     # npc id -> unread count
var offers: Array = []   # requests made TO the player: {id, from, give, want, on_accept, on_reject, text}
var listings: Array = [] # the trade hall: {id, from, give, want, note, mine}
var ambient_on := true
var zone_people := 9931

var _ambient_t := 3.0
var _rng := RandomNumberGenerator.new()
var _next_id := 1


func _ready() -> void:
	_rng.randomize()


func clear() -> void:
	channels = {"hall": [], "group": [], "sys": []}
	pms = {}
	offers = []
	listings = []
	unread = {"hall": 0, "group": 0, "pm": 0, "trade": 0}
	pm_unread = {}


func to_dict() -> Dictionary:
	return {"channels": channels, "pms": pms, "offers": offers, "listings": listings, "zone_people": zone_people, "next": _next_id}


func from_dict(d: Dictionary) -> void:
	channels = d.get("channels", channels)
	pms = d.get("pms", {})
	offers = d.get("offers", [])
	listings = d.get("listings", [])
	zone_people = int(d.get("zone_people", 9931))
	_next_id = int(d.get("next", 1))


# ---------------------------------------------------------------------------
# messages
# ---------------------------------------------------------------------------

func _msg(from: String, text: String, sys := false) -> Dictionary:
	return {"from": from, "t": text, "time": GS.clock_text(), "day": GS.day, "sys": sys}


func post(ch: String, from: String, text: String, sys := false) -> void:
	if ch == "pm":
		pm(from, text)
		return
	if from != "random" and from != "系统" and from != "me" and DB.npcs.has(from) and GS.is_blocked(from):
		return
	var name := from
	if from == "random":
		name = random_name()
	elif DB.npcs.has(from) or from == "me":
		name = DB.npc_name(from)
	var m := _msg(name, text, sys)
	m["id"] = from
	if not channels.has(ch):
		channels[ch] = []
	channels[ch].append(m)
	if channels[ch].size() > MAX_KEEP:
		channels[ch].pop_front()
	unread[ch] = int(unread.get(ch, 0)) + 1
	message.emit(ch, m)
	unread_changed.emit()


func pm(npc: String, text: String, from_me := false) -> void:
	if not from_me and GS.is_blocked(npc):
		return
	if not pms.has(npc):
		pms[npc] = []
	var m := _msg(GS.nick if from_me else DB.npc_name(npc), text)
	m["me"] = from_me
	pms[npc].append(m)
	if pms[npc].size() > MAX_KEEP:
		pms[npc].pop_front()
	if not from_me:
		unread["pm"] = int(unread["pm"]) + 1
		pm_unread[npc] = int(pm_unread.get(npc, 0)) + 1
	GS.npc_state(npc)["met"] = true
	message.emit("pm:" + npc, m)
	unread_changed.emit()


func log_sys(text: String) -> void:
	channels["sys"].append(_msg("系统", text, true))
	if channels["sys"].size() > MAX_KEEP:
		channels["sys"].pop_front()


func mark_read(ch: String) -> void:
	if ch.begins_with("pm:"):
		var npc := ch.substr(3)
		unread["pm"] = maxi(0, int(unread["pm"]) - int(pm_unread.get(npc, 0)))
		pm_unread.erase(npc)
	else:
		unread[ch] = 0
	unread_changed.emit()


## Unread messages that matter to the player (hall chatter is not counted).
func important_unread() -> int:
	return int(unread["pm"]) + int(unread["trade"]) + int(unread.get("group", 0))


func random_name() -> String:
	var names: Array = DB.chat_ambient.get("names", [])
	if names.size() > 0 and _rng.randf() < 0.6:
		return names[_rng.randi() % names.size()]
	return "玩家%04d" % _rng.randi_range(1, 9999)


# ---------------------------------------------------------------------------
# ambient chatter (only while driving or at night, never during scenes)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not ambient_on or GS.phase == "title":
		return
	_ambient_t -= delta
	if _ambient_t > 0.0:
		return
	_ambient_t = _rng.randf_range(2.5, 7.0)
	var pool: Array = []
	pool.append_array(DB.chat_ambient.get(str(GS.day), []))
	pool.append_array(DB.chat_ambient.get("any", []))
	if pool.is_empty():
		return
	var total := 0.0
	for m in pool:
		total += float(m.get("weight", 1))
	var r := _rng.randf() * total
	for m in pool:
		r -= float(m.get("weight", 1))
		if r <= 0.0:
			if m.has("if") and not Story._cond(m["if"]):
				return
			post("hall", m.get("from", "random"), Story._fmt(m.get("t", "")))
			return


# ---------------------------------------------------------------------------
# trade
# ---------------------------------------------------------------------------

## A request made to the player (private trade, from a story scene).
func add_offer(o: Dictionary) -> void:
	o = o.duplicate(true)
	o["oid"] = _next_id
	_next_id += 1
	offers.append(o)
	unread["trade"] = int(unread["trade"]) + 1
	unread_changed.emit()
	if o.has("text"):
		pm(o.get("from", ""), Story._fmt(o["text"]))
	GS.toast.emit("%s 向你发起交易（光屏·交易）" % DB.npc_name(o.get("from", "")))
	offers_changed.emit()


func resolve_offer(o: Dictionary, accept: bool) -> bool:
	if accept:
		var want: Dictionary = o.get("want", {})
		if not GS.has_all(want):
			return false
		GS.take_all(want)
		GS.give_all(o.get("give", {}))
		if o.has("from"):
			GS.npc_log(o["from"], "交易：给出%s，换来%s" % [DB.items_text(want), DB.items_text(o.get("give", {}))])
	offers.erase(o)
	unread["trade"] = mini(int(unread["trade"]), offers.size())
	offers_changed.emit()
	unread_changed.emit()
	var cmds: Array = o.get("on_accept" if accept else "on_reject", [])
	if not cmds.is_empty():
		Story.run(cmds)
	return true


func add_listing(l: Dictionary) -> void:
	l = l.duplicate(true)
	l["lid"] = _next_id
	_next_id += 1
	listings.push_front(l)
	if listings.size() > 60:
		listings.pop_back()
	listings_changed.emit()


## The player takes someone's listing: pay `want`, receive `give`.
func take_listing(l: Dictionary) -> String:
	if l.get("mine", false):
		return "这是你自己的挂单"
	if GS.is_blocked(l.get("from", "")):
		return "对方已被你拉黑"
	var want: Dictionary = l.get("want", {})
	if not GS.has_all(want):
		return "你的物资不够：需要 " + DB.items_text(want)
	GS.take_all(want, true)
	GS.give_all(l.get("give", {}), true)
	listings.erase(l)
	if DB.npcs.has(l.get("from", "")):
		GS.npc_log(l["from"], "交易大厅：用%s换了%s" % [DB.items_text(want), DB.items_text(l.get("give", {}))])
	listings_changed.emit()
	if l.has("on_take"):
		Story.run(l["on_take"])
	return ""


## The player posts a listing; strangers answer later if the deal is fair.
func post_listing(give: Dictionary, want: Dictionary) -> String:
	if not GS.has_all(give):
		return "物资不够"
	GS.take_all(give, true)
	add_listing({"from": "me", "give": give, "want": want, "mine": true, "age": 0.0})
	return ""


func cancel_listing(l: Dictionary) -> void:
	if l.get("mine", false):
		GS.give_all(l.get("give", {}), true)
	listings.erase(l)
	listings_changed.emit()


func _value(d: Dictionary) -> float:
	var v := 0.0
	for k in d:
		v += DB.item_value(k) * float(d[k])
	return v


var _market_t := 4.0


func _physics_process(delta: float) -> void:
	if GS.phase == "title":
		return
	_market_t -= delta
	if _market_t > 0.0:
		return
	_market_t = _rng.randf_range(3.0, 6.0)
	# strangers answer the player's fair listings (food sells fastest)
	for l in listings.duplicate():
		if not l.get("mine", false):
			continue
		l["age"] = float(l.get("age", 0.0)) + 1.0
		var give_v := _value(l["give"])
		var want_v := _value(l["want"])
		var ratio := give_v / maxf(want_v, 0.01)
		var food := false
		for k in l["give"]:
			if DB.item(k).get("kind", "") in ["food", "drink", "medicine"]:
				food = true
		var p: float = clampf((ratio - 0.7) * 0.6, 0.0, 0.9) + (0.25 if food else 0.0) + l["age"] * 0.02
		if _rng.randf() < p:
			listings.erase(l)
			GS.give_all(l["want"], true)
			var who := random_name()
			post("trade", "系统", "%s 用 %s 换走了你的 %s" % [who, DB.items_text(l["want"]), DB.items_text(l["give"])], true)
			GS.toast.emit("交易成功：获得 " + DB.items_text(l["want"]))
			listings_changed.emit()
	# and post their own listings from the day's market table
	var market: Array = DB.road_events.get("market", [])
	if market.size() > 0 and listings.filter(func(x): return not x.get("mine", false)).size() < 18:
		var m: Dictionary = market[_rng.randi() % market.size()]
		if int(m.get("min_day", 1)) <= GS.day and int(m.get("max_day", 99)) >= GS.day:
			add_listing({"from": m.get("from", random_name()), "give": m["give"], "want": m["want"], "note": m.get("note", "")})
