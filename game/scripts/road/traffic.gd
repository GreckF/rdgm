class_name RoadTraffic
extends Node
## Other players. As in the novel, every player normally has a road to
## themselves: other vehicles only show up when a parallel road runs beside
## ours for a while (rare, announced by the system). Then there is a stream
## of cars over there, and now and then one crosses over onto our road -
## sometimes the junk collector. Each car keeps its player name for good and
## talks in the zone hall under that name. Tapping a car: greet / trade.

## base model -> colour variants (sprite sets npc_<base>[_<colour>])
const MODELS := {
	"sedan": [""], "suv": ["", "_black", "_sand", "_white"], "ebike": ["", "_pink", "_yellow", "_white"],
	"bike": [""], "moto": ["", "_blue", "_black"], "tractor": ["", "_red"],
	"bigtruck": ["", "_blue", "_green"], "pickup": ["_white", "_orange", "_grey"],
	"minivan": ["_white", "_blue", "_yellow"], "etri": ["_red", "_green", "_blue"],
}
## how common each model is among players
const MODEL_W := {"etri": 3.0, "ebike": 2.5, "bike": 1.5, "moto": 2.0, "sedan": 2.0, "minivan": 1.5,
	"suv": 1.2, "pickup": 1.2, "tractor": 0.7, "bigtruck": 0.5}
const COLORS := ["#8a3b32", "#3b5a8a", "#c9c2b0", "#2f3a2f", "#6e6e78", "#b0863a"]
## what drivers say in the zone hall while they're near us
const ROAD_TALK := ["哟，旁边路上有个开三轮的！", "平行公路！终于见到活人了", "隔壁的，前面有箱子没？", "这破路什么时候是个头",
	"有人组队吗？", "嘀嘀——看见你了", "姐妹冲啊", "我这边路上全是钉子，你们呢？", "隔壁的电车挺新啊", "收物资，高价换水"]

var w: RoadWorld
var parallel_on := false
var _t := 4.0
var _was_par := false
var _junk_done := false
var _talk_t := 6.0
var _pt := 3.0
var _rng := RandomNumberGenerator.new()


func _init(world: RoadWorld) -> void:
	w = world
	_rng.randomize()


func _ready() -> void:
	Chat.message.connect(_on_chat)


func npcs() -> Array:
	return w.things.filter(func(t): return t.kind == "npc" and not t.scripted)


func tick(dt: float) -> void:
	# move every NPC vehicle (scripted ones too)
	for t in w.things:
		if t.kind != "npc":
			continue
		if t.follow:
			t.npc_speed = w.speed
		var v: float = t.npc_speed
		if t.sub == "junk":
			# once alongside, the junk man keeps pace for a while so you can wave him down
			var pace: float = t.get_meta("pace", 25.0)
			if pace > 0.0 and absf(t.s - w.cam_s) < 3.0 and absf(t.l - w.veh_l) > 1.3:
				t.set_meta("pace", pace - dt)
				v = w.speed
		# stop at a red light ahead of them
		for x in w.things:
			if x.kind == "light" and x.light_state == "red":
				var dsl: float = x.s - t.s
				if dsl > 0.0 and dsl < 3.5 and absf(t.l) < 6.0:
					v = minf(v, maxf(0.0, (dsl - 1.0) * 8.0))
		# don't drive into us from behind
		if absf(t.l - w.veh_l) < 1.3 and t.s < w.cam_s and w.cam_s - t.s < 4.5:
			v = minf(v, w.speed)
		t.s += v * RM.VIS * dt
		t.moving = v > 1.0
		if t.sub == "junk" and t.bubble_t <= 0.0 and _rng.randf() < dt * 0.25:
			t.say(SHOUTS[_rng.randi() % SHOUTS.size()], 3.5)
	if w.state != "drive" or Story.running:
		return
	var par: bool = w.stager.parallel_at(w.cam_s)
	if _was_par and not par and not w.stager.parallel_at(w.cam_s + 20.0):
		w.ui.toast("平行公路没入了浓雾，路上又只剩你一个人了")
	_was_par = par
	if not w.stager.parallel_at(w.cam_s + 20.0):
		return
	# the parallel road: a stream of other players
	_pt -= dt
	if _pt <= 0.0:
		_pt = _rng.randf_range(2.5, 6.0)
		_spawn_parallel()
	# where the roads run side by side, now and then someone crosses over
	_t -= dt
	if par and _t <= 0.0:
		_t = _rng.randf_range(8.0, 16.0)
		if npcs().filter(func(n): return absf(n.l) < 6.0).size() < 2:
			_spawn_main()
	# drivers nearby chat in the zone hall under their own names
	_talk_t -= dt
	if _talk_t <= 0.0:
		_talk_t = _rng.randf_range(7.0, 15.0)
		var near := npcs().filter(func(n): return absf(n.s - w.cam_s) < 14.0 and n.sub != "junk")
		if not near.is_empty():
			var t: RoadThing = near[_rng.randi() % near.size()]
			Chat.post("hall", t.label, ROAD_TALK[_rng.randi() % ROAD_TALK.size()])


## A random parallel road (road_events "parallel"): at most one a day, never
## on top of a station lot, announced by the system.
func parallel_event(c: Dictionary) -> void:
	if GS.flags.get("parallel_day", 0) == GS.day or w.stager.parallel_s1 > w.cam_s:
		return
	if not c.get("force", false):
		# decide once a day: ~40% of days get one, somewhere along the day's drive
		if GS.flags.get("parallel_roll", 0) != GS.day:
			GS.flags["parallel_roll"] = GS.day
			GS.flags["parallel_km"] = _rng.randf_range(8.0, 50.0) if _rng.randf() < 0.4 else -1.0
		var at: float = GS.flags.get("parallel_km", -1.0)
		if at < 0.0 or GS.km_today < at:
			return
	var ahead := float(c.get("ahead", 30.0))
	var length := float(c.get("length", _rng.randf_range(450.0, 700.0)))
	for lot in w.stager.lots:
		if float(lot[1]) > w.cam_s and float(lot[0]) < w.cam_s + ahead + length:
			return
	GS.flags["parallel_day"] = GS.day
	_junk_done = false
	_t = 3.0
	w.stager.parallel_road(ahead, length)
	var msg := "【系统提示】前方你的公路将与其他玩家的公路短暂平行。平行公路上的玩家可以互相看见，也可能并入你的道路，请注意安全。"
	Chat.log_sys(msg)
	Sfx.play("sys_chime")
	w.ui.banner("前方出现平行公路")
	w.ui.toast(msg)


## A random player vehicle: [sub, colour layer look]
func _pick_model() -> String:
	var total := 0.0
	for m in MODEL_W:
		total += float(MODEL_W[m])
	var r := _rng.randf() * total
	var base := "sedan"
	for m in MODEL_W:
		r -= float(MODEL_W[m])
		if r <= 0.0:
			base = m
			break
	var opts: Array = []
	for v in MODELS[base]:
		if RM.sprite_set("npc_" + base + v):
			opts.append(base + v)
	return opts[_rng.randi() % opts.size()] if not opts.is_empty() else "sedan"


# ---------------------------------------------------------------------------
# the junk collector: a slow motor trike piled with scrap; buys your junk for
# coins and sells odd parts off the back
# ---------------------------------------------------------------------------

const JUNK_CHANCE := 0.3        # per crossing-over car, at most one per parallel road
const SHOUTS := ["高价回收——旧冰箱、旧电视、旧手机——", "收废铁、收塑料、收橡胶——", "破铜烂铁都要——价格公道——", "收破烂咯——"]
## what he buys (id -> coins each); he pays more to a 〖废品回收工〗
const BUYS := {"plastic": 0.6, "iron_block": 0.7, "glass": 0.6, "rubber": 0.8, "iron_wire": 0.3, "nail": 0.1,
	"screw": 0.2, "wood_block": 0.4, "cloth": 0.8, "leather": 1.2, "electric_wire": 1.6}
## what is on the back of the trike: [id, n, price]
const SELLS := [["electric_wire", 1, 4.0], ["rubber", 2, 3.0], ["screw", 6, 2.0], ["iron_wire", 5, 3.0],
	["battery", 1, 3.0], ["glass", 2, 2.5], ["leather", 1, 3.0], ["plastic", 3, 2.5], ["nylon_rope", 1, 2.0]]


func _spawn_junk(lane_i: int) -> void:
	_junk_done = true
	var t := w.add_thing("npc", "junk", w.AHEAD - 2.0, RM.LANES[lane_i], {"name": "收破烂的老王"})
	t.npc_speed = maxf(12.0, w.speed - _rng.randf_range(20.0, 30.0))   # slow: easy to catch up
	t.solid = true
	t.say(SHOUTS[0], 4.0)
	if w.stager.parallel_at(w.cam_s):
		_cross_over(t, RM.LANES[lane_i])


## Slide a car over from the parallel road into one of our lanes.
func _cross_over(t: RoadThing, to_l: float) -> void:
	t.l = RoadStage.PAR_L
	var tw := t.create_tween()
	tw.tween_property(t, "l", to_l, 2.6).set_trans(Tween.TRANS_SINE)


func _junk_interact(t: RoadThing) -> void:
	var pro: bool = GS.has("scrap_worker_badge")
	var i: int = await w.ui.choose(["卖废品给他", "看看他车上有什么", "不理他"],
			"收破烂的老王：" + ("哟，同行啊！给你个好价。" if pro else "姑娘，有破烂没？价格公道！"))
	if i == 0:
		var opts: Array = []
		var ids: Array = []
		var rate := 1.3 if pro else 1.0
		for id in BUYS:
			var n := GS.count(id)
			if n > 0 and DB.items.has(id):
				opts.append("%s ×%d → %.1f 求生币" % [DB.items[id].get("name", id), n, n * float(BUYS[id]) * rate])
				ids.append(id)
		if ids.is_empty():
			t.say("你这也没啥能收的啊")
			return
		opts.append("算了")
		var k: int = await w.ui.choose(opts, "卖哪样？（整组卖）")
		if k < 0 or k >= ids.size():
			return
		var id2: String = ids[k]
		var n2 := GS.count(id2)
		var pay := snappedf(n2 * float(BUYS[id2]) * rate, 0.1)
		t.set_meta("pace", 0.0)
		GS.take(id2, n2)
		GS.stat_add("coins", pay)
		Sfx.play("item_get", 0.7)
		t.say(["成交！", "爽快！", "下回还找我啊"][_rng.randi() % 3])
		w.ui.toast("卖出 %s ×%d，得 %.1f 求生币" % [DB.items[id2].get("name", id2), n2, pay])
	elif i == 1:
		var stock: Array = SELLS.duplicate()
		stock.shuffle()
		stock = stock.filter(func(x): return DB.items.has(x[0])).slice(0, 3)
		var opts2: Array = []
		for x in stock:
			opts2.append("%s ×%d — %.1f 求生币" % [DB.items[x[0]].get("name", x[0]), x[1], x[2]])
		opts2.append("不要了")
		var k2: int = await w.ui.choose(opts2, "老王掀开车斗上的编织袋（你有 %.1f 求生币）" % GS.coins)
		if k2 < 0 or k2 >= stock.size():
			return
		var pick: Array = stock[k2]
		if GS.coins < float(pick[2]):
			t.say("钱不够啊姑娘，下回吧")
			return
		GS.stat_add("coins", -float(pick[2]))
		GS.give(pick[0], int(pick[1]))
		t.say("拿好！")


func _name() -> String:
	return Chat.random_name()


func _spawn_main() -> void:
	# a lane that is not ours
	var lanes: Array = [0, 1, 2, 3].filter(func(i): return i != w.lane)
	var lane_i: int = lanes[_rng.randi() % lanes.size()]
	var faster := _rng.randf() < 0.55
	var kind := _pick_model()
	if not _junk_done and _rng.randf() < JUNK_CHANCE:
		_spawn_junk(lane_i)
		return
	var sp := w.speed + (_rng.randf_range(12.0, 30.0) if faster else -_rng.randf_range(15.0, 30.0))
	sp = maxf(sp, 15.0)
	var ahead := _rng.randf_range(2.0, 6.0) if faster else w.AHEAD - 2.0
	var t := w.add_thing("npc", kind, ahead, RM.LANES[lane_i], {"name": _name(), "color": COLORS[_rng.randi() % COLORS.size()]})
	t.npc_speed = sp
	t.solid = true
	_cross_over(t, RM.LANES[lane_i])
	if _rng.randf() < 0.35:
		t.say(["哟，三轮车！", "前面有箱子，别跟我抢啊", "姐妹冲啊", "这破路什么时候是个头", "嘀嘀——"][_rng.randi() % 5])


func _spawn_parallel() -> void:
	var kind := _pick_model()
	var l := RoadStage.PAR_L + (RM.LANES[1] if _rng.randf() < 0.5 else RM.LANES[2])
	var faster := _rng.randf() < 0.5
	var t := w.add_thing("npc", kind, -10.0 if faster else w.AHEAD + 2.0, l, {"name": _name(), "color": COLORS[_rng.randi() % COLORS.size()], "parallel": true})
	t.npc_speed = maxf(15.0, w.speed + (_rng.randf_range(10.0, 25.0) if faster else -_rng.randf_range(10.0, 25.0)))
	t.interact = ""


## A hall message from a driver who is on screen pops up over their car.
## (Names never change: only the car whose player sent it speaks.)
func _on_chat(ch: String, msg: Dictionary) -> void:
	if ch != "hall" or msg.get("sys", false):
		return
	var from := str(msg.get("from", ""))
	for t in npcs():
		if t.label == from and absf(t.s - w.cam_s) < 18.0:
			t.say(str(msg.get("t", "")))
			return


## The player tapped a car: greet, trade, or let it go.
func interact(t: RoadThing) -> void:
	if t.sub == "junk":
		await _junk_interact(t)
		return
	var who := t.label
	var i: int = await w.ui.choose(["按喇叭打招呼", "问问有没有东西换", "不理他"], "%s（%s）" % [who, t.kind_name()])
	match i:
		0:
			Sfx.play("horn_small", 0.8)
			t.say(["嗨！", "三轮车小姐姐好！", "加个好友呗", "看路看路！"][randi() % 4])
			Chat.post("hall", who, ["刚在路上遇到一个开三轮的，还挺可爱", "平行公路这边人好多啊", "有人一起组队吗"][randi() % 3])
		1:
			var gives := ["compressed_biscuit", "mineral_water", "battery", "rubber", "glass", "iron_block", "nail"]
			var wants := ["egg", "dried_noodles", "meat_bun", "domestic_water", "plastic", "screw"]
			var g: String = gives[randi() % gives.size()]
			var wn: String = wants[randi() % wants.size()]
			if not DB.items.has(g) or not DB.items.has(wn):
				t.say("算了算了")
				return
			Chat.add_offer({"from": who, "give": {g: 1 + randi() % 3}, "want": {wn: 1 + randi() % 3}, "text": "路上碰见也是缘分，换不换？"})
			t.say("光屏上发你了！")
		_:
			pass
