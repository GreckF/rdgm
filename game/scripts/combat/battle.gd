class_name Battle
extends Node2D
## On-foot fight on the road surface, real-time with pause (design/combat.md).
## Click the ground to move, click a monster to attack it (the heroine then
## auto-attacks), Space pauses and you can still give orders. K kicks — a
## monster kicked past the gravel edge vanishes in the black fog (novel).
## Shift rolls (i-frames), 1–4 use items. Option explore:true = walking on
## the road without monsters, interacting with boxes, "上车" to end.
##
## Interface (unchanged): var won: bool = await Battle.new().run(world, id, opts)
## opts: n, first_strike, respawn, time_box, end_prompt, explore, start_s/start_l

signal finished(won: bool)

const PICK_R := 28.0             # px, generous for touch

static var _stack: Array = []    # nested battles (a box opened while exploring)

var world: RoadWorld
var me: Combatant
var units: Array[Combatant] = []
var kill_count := 0
var time := 0.0
var hud: CombatHUD

var _opts := {}
var _mdef := {}
var _mid := ""
var _done := false
var _won := false
var _explore := false
var _paused := false
var _suspended := false
var _susp_n := 0
var _autopaused := false
var _rng := RandomNumberGenerator.new()
var _weapon := {}
var _ground: Node2D
var _tokens: Array[Combatant] = []
var _floaters: Array = []        # [road pos, text, color, t, size]
var _projectiles: Array = []     # {p, v, t, from}
var _loot: Array = []            # {p, drop, coins, t}
var _dust: Array = []            # [road pos, r, t]
var _order := {}                 # {"kind": "move", "p": Vector2} | {"kind": "attack", "u": Combatant}
var _pending_kick := false
var _pending_kick_t := 0.0
var _queued: Array[String] = []
var _kick_cd := 0.0
var _roll_cd := 0.0
var _item_cd := 0.0
var _hitstop := 0.0
var _shake_amp := 0.0
var _shake_t := 0.0
var _respawn_t := 0.0
var _hover: Combatant
var _near_thing: RoadThing
var _near_car := false
var _parent: Battle
var _end_hint := false
var _saw_shake := 0.0
var _clear_t := 0.0


# ---------------------------------------------------------------------------
# entry
# ---------------------------------------------------------------------------

func run(w: RoadWorld, id: String, c: Dictionary) -> bool:
	world = w
	z_index = 3
	_rng.randomize()
	_opts = c
	_explore = bool(c.get("explore", false))
	if _stack.size() > 0:
		_parent = _stack.back() as Battle
	_stack.append(self)
	if _parent:
		_parent._suspend(true)
	_ground = Node2D.new()
	_ground.z_index = -5
	_ground.draw.connect(_draw_ground)
	w.add_child(_ground)
	_weapon = CombatRules.weapon()
	# the heroine steps out beside the vehicle (or where she was walking)
	me = Combatant.new()
	me.hero = true
	me.name = GS.nick
	me.max_hp = 100.0
	me.hp = GS.health
	me.size = 0.35
	me.mass = 1.0
	me.s = w.cam_s + 0.5
	me.l = w.veh_l - 1.4
	if _parent:
		me.s = _parent.me.s
		me.l = _parent.me.l
		me.facing = _parent.me.facing
	me.s = float(c.get("start_s", me.s))
	me.l = float(c.get("start_l", me.l))
	_clamp_unit(me)
	w.ents.add_child(CombatFigure.new().setup(me))
	# enemies: "rat", "rat*3", or c.n
	var mid := id
	var n := int(c.get("n", 1))
	if id.contains("*"):
		mid = id.get_slice("*", 0)
		n = int(id.get_slice("*", 1))
	_mid = mid
	if mid != "":
		_mdef = DB.monsters.get(mid, {"name": mid, "hp": 20, "atk": 3, "speed": 2.0})
		var stun := 1.5 if bool(c.get("first_strike", false)) else 0.5
		for i in n:
			_spawn_unit(i, n, stun, false)
	else:
		n = 0
	hud = CombatHUD.new()
	w.ui.root.add_child(hud)
	hud.setup(self)
	var ui := w.ui
	if _explore:
		ui.banner("下车徒步  点地面走动 · 靠近箱子点按钮交互 · 点「上车」回车上" if ui._touch_wanted() else "下车徒步  点地面走动 · 靠近箱子按[E]交互 · 点「上车」回车上")
	elif ui._touch_wanted():
		ui.banner("战斗！点怪攻击 · 点地面走位 · 右侧按钮暂停/踢/翻滚 · 底栏用药")
	else:
		ui.banner("战斗！点怪攻击 · 点地面走位 · [空格]暂停下令 · [K]踢 [Shift]翻滚 [1-4]用药")
	if c.has("end_prompt"):
		ui.toast("按 [E] / 点击按钮 %s" % c["end_prompt"])
		w.hint_btn.text = "[E] " + String(c["end_prompt"])
		w.hint_btn.visible = true
		w.hint_btn.set_meta("battle_end", true)
		_end_hint = true
	if bool(c.get("first_strike", false)) and n > 0:
		ui.toast("先手！怪物还没反应过来")
	while not _done:
		await get_tree().physics_frame
	await _cleanup()
	finished.emit(_won)
	return _won


func _cleanup() -> void:
	# whatever was dropped and not picked up goes into the bag
	for lt in _loot:
		_give_loot(lt as Dictionary)
	_loot.clear()
	_set_shake_offset(Vector2.ZERO)
	if _end_hint and is_instance_valid(world.hint_btn):
		world.hint_btn.visible = false
		world.hint_btn.remove_meta("battle_end")
	if me.figure:
		me.figure.queue_free()
	for u in units:
		var f := u.figure
		if is_instance_valid(f):
			var tw := f.create_tween()
			tw.tween_property(f, "modulate:a", 0.0, 0.3)
			tw.tween_callback(f.queue_free)
	if is_instance_valid(hud):
		hud.queue_free()
	if is_instance_valid(_ground):
		_ground.queue_free()
	_stack.erase(self)
	if _parent:
		_parent.me.s = me.s
		_parent.me.l = me.l
		_parent.me.facing = me.facing
		_parent._suspend(false)


func _exit_tree() -> void:
	_stack.erase(self)


## Hidden while a nested battle (or a box/scene) runs on top of this one.
func _suspend(on: bool) -> void:
	_susp_n = maxi(_susp_n + (1 if on else -1), 0)
	_suspended = _susp_n > 0
	var on_top: bool = _stack.is_empty() or _stack.back() == self
	if me and me.figure:
		me.figure.visible = on_top
	for u in units:
		if u.figure:
			u.figure.visible = on_top
	if is_instance_valid(hud):
		hud.visible = not _suspended
	if is_instance_valid(_ground):
		_ground.visible = not _suspended
	visible = not _suspended


func hero_hidden() -> bool:
	return _suspended


func _spawn_unit(i: int, n: int, stun: float, edge: bool) -> void:
	var def := _mdef
	var u := Combatant.new()
	u.id = _mid
	u.def = def
	u.prof = CombatRules.profile(_mid, def)
	u.name = String(def.get("name", _mid))
	u.vs = {"green": bool(def.get("green", false)), "human": bool(def.get("human", false))}
	u.max_hp = float(def.get("hp", 20))
	u.hp = u.max_hp
	u.atk = float(def.get("atk", 3))
	u.spd = float(def.get("speed", 2.0))
	u.size = float(def.get("size", 0.45))
	u.mass = float(u.prof.get("mass", 1.0))
	u.index = units.size()
	u.orbit = 1.0 if _rng.randf() < 0.5 else -1.0
	u.cd = _rng.randf_range(0.3, 1.0)
	if edge:
		# fresh ones run in from the far edges of the screen
		var ahead := _rng.randf() < 0.6
		u.l = _rng.randf_range(-4.5, 4.5)
		var b := _s_bounds(u.l, 40.0)
		u.s = b.y - 0.3 if ahead else b.x + 0.3
	else:
		u.s = me.s + _rng.randf_range(2.5, 4.5) * (1.0 if _rng.randf() < 0.7 else -1.0)
		u.l = clampf(me.l + _rng.randf_range(-2.0, 2.0) + (i - n / 2.0) * 0.8, -4.8, 4.8)
	u.stun = stun
	u.facing = u.dir_to(me)
	_clamp_unit(u)
	world.ents.add_child(CombatFigure.new().setup(u))
	units.append(u)


# ---------------------------------------------------------------------------
# screen bounds: units stay on screen and the heroine on the road
# ---------------------------------------------------------------------------

## Visible s range (absolute) for a lateral position, feet on screen.
func _s_bounds(l: float, mx := 28.0) -> Vector2:
	# the fight area in world pixels: clear of the HUD (right-hand buttons,
	# top panel, bottom hot bar); proportions of the current view
	var vis := get_viewport_rect().size
	var right := vis.x * (0.75 if vis.x >= vis.y else 0.8)
	var top := vis.y * (120.0 / 720.0 if vis.x >= vis.y else 0.16)
	var bottom := vis.y * (505.0 / 720.0 if vis.x >= vis.y else 0.72)
	var o := world.global_position
	var a := RM.ALONG
	var c := RM.ACROSS
	var lo := (mx - o.x - c.x * l) / a.x
	var hi := (right - mx - o.x - c.x * l) / a.x
	hi = minf(hi, (top - o.y - c.y * l) / a.y)
	lo = maxf(lo, (bottom - o.y - c.y * l) / a.y)
	if lo > hi:
		var m := (lo + hi) * 0.5
		return Vector2(m, m) + Vector2(world.cam_s, world.cam_s)
	return Vector2(lo, hi) + Vector2(world.cam_s, world.cam_s)


func _clamp_unit(u: Combatant) -> bool:
	var clamped := false
	if u.hero:
		var l2 := clampf(u.l, -CombatRules.HERO_MAX_L, CombatRules.HERO_MAX_L)
		clamped = l2 != u.l
		u.l = l2
	elif not (u.state == "charge" or u.push.length() > 1.0):
		var l3 := clampf(u.l, -RM.FOG + 0.25, RM.FOG - 0.25)
		clamped = l3 != u.l
		u.l = l3
	var b := _s_bounds(clampf(u.l, -RM.HALF, RM.HALF), 28.0 if u.hero else 20.0)
	var s2 := clampf(u.s, b.x, b.y)
	if s2 != u.s:
		clamped = true
		u.s = s2
		u.push.x = 0.0
	return clamped


func _road_point(local: Vector2) -> Vector2:
	var r := RM.to_road(local)
	return Vector2(r.x + world.cam_s, r.y)


func _screen(s: float, l: float, h := 0.0) -> Vector2:
	return RM.to_screen(s - world.cam_s, l, h)


# ---------------------------------------------------------------------------
# input
# ---------------------------------------------------------------------------

func _unhandled_input(e: InputEvent) -> void:
	if _done or _suspended or world == null or world.busy():
		return
	if e is InputEventKey:
		var k := e as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.physical_keycode:
			KEY_SPACE, KEY_P, KEY_ESCAPE:
				set_paused(not _paused)
				get_viewport().set_input_as_handled()
			KEY_1, KEY_2, KEY_3, KEY_4:
				use_slot(k.physical_keycode - KEY_1)
				get_viewport().set_input_as_handled()
			KEY_SHIFT:
				roll()
				get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if not mb.pressed or not mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		var lp := world.get_local_mouse_position()
		var u := _pick(lp)
		if u:
			order_attack(u)
		elif mb.button_index == MOUSE_BUTTON_LEFT or not _explore:
			order_move(_road_point(lp))
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseMotion:
		_hover = _pick(world.get_local_mouse_position())


func _pick(lp: Vector2) -> Combatant:
	var best: Combatant = null
	var bd := PICK_R
	for u in units:
		if u.dead or not u.figure:
			continue
		var feet := _screen(u.s, u.l)
		var h := u.figure.top()
		var cy := clampf(lp.y, feet.y - h, feet.y)
		var d := lp.distance_to(Vector2(feet.x, cy))
		var r := maxf(bd, u.size * 40.0)
		if d < r and d < bd + u.size * 20.0:
			bd = d
			best = u
	return best


func set_paused(p: bool) -> void:
	if _explore and units.is_empty():
		p = false
	_paused = p
	for u in units:
		if u.figure:
			u.figure.set_paused(p)
	if me.figure:
		me.figure.set_paused(p)
	if not p:
		for q in _queued:
			_do_action(q)
		_queued.clear()


func is_paused() -> bool:
	return _paused


func order_move(p: Vector2) -> void:
	_order = {"kind": "move", "p": p}
	_pending_kick = false
	me.target = null
	_cancel_windup()


func order_attack(u: Combatant) -> void:
	_order = {"kind": "attack", "u": u}
	me.target = u


func kick() -> void:
	if _paused:
		_queue("kick")
	else:
		_do_action("kick")


func roll() -> void:
	if _paused:
		_queue("roll")
	else:
		_do_action("roll")


func use_slot(i: int) -> void:
	if _paused:
		_queue("item%d" % i)
	else:
		_do_action("item%d" % i)


func _queue(a: String) -> void:
	if not a in _queued:
		_queued.append(a)
		var nm: String = {"kick": "踢", "roll": "翻滚"}.get(a, "用物品")
		float_text(me, "待命：" + nm, Color(0.7, 0.85, 1.0))


func _do_action(a: String) -> void:
	if me.dead:
		return
	if a == "kick":
		if _kick_cd > 0.0:
			float_text(me, "踢还在冷却", Color(0.7, 0.7, 0.7))
			return
		_pending_kick = true
		_pending_kick_t = 1.5
	elif a == "roll":
		_start_roll(_kb_dir())
	elif a.begins_with("item"):
		_use_item(int(a.substr(4)))


func _kb_dir() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_action_pressed("throttle"): v.y -= 1
	if Input.is_action_pressed("brake"): v.y += 1
	if Input.is_action_pressed("steer_left"): v.x -= 1
	if Input.is_action_pressed("steer_right"): v.x += 1
	if v == Vector2.ZERO:
		return Vector2.ZERO
	return RM.screen_dir_to_road(v)


func _poll_actions() -> void:
	if Input.is_action_just_pressed("attack") and not Input.is_physical_key_pressed(KEY_SPACE):
		var t := _nearest(me, 8.0)
		if t:
			order_attack(t)
	if Input.is_action_just_pressed("kick"):
		kick()
	if Input.is_action_just_pressed("interact") and _explore:
		explore_interact()


# ---------------------------------------------------------------------------
# frame
# ---------------------------------------------------------------------------

func _physics_process(dt: float) -> void:
	if _done or world == null or _suspended:
		return
	if world.busy():
		_place()
		return
	_poll_actions()
	_update_shake(dt)
	if _paused:
		_place()
		_redraw()
		return
	if _hitstop > 0.0:
		_hitstop -= dt
		_place()
		return
	# fixed small sub-steps: tests run with time_scale 8 (dt ≈ 0.27 s)
	var steps := ceili(dt / 0.034)
	for i in steps:
		if _done or _suspended or _paused:
			break
		_step(dt / steps)
	_place()
	_redraw()


func _step(dt: float) -> void:
	time += dt
	_kick_cd -= dt
	_roll_cd -= dt
	_item_cd -= dt
	if GameUI.autoplay:
		_autoplay_brain()
	var hv := _hero_tick(dt)
	_move(me, hv, dt)
	var alive := 0
	for u in units:
		if u.dead:
			continue
		alive += 1
		u.flash -= dt
		u.stun -= dt
		_tick_poison(u, dt)
		if u.dead:
			continue
		var v := MonsterAI.think(self, u, dt)
		_move(u, v, dt)
		if not u.dead and absf(u.l) > RM.FOG:
			_fog_kill(u)
		_anim_monster(u, v)
	_separate()
	_tick_projectiles(dt)
	_tick_loot(dt)
	_tick_fx(dt)
	_check_end(dt, alive)


func _redraw() -> void:
	queue_redraw()
	if is_instance_valid(_ground):
		_ground.queue_redraw()
	if is_instance_valid(hud):
		hud.refresh()


func _check_end(dt: float, alive: int) -> void:
	if _done:
		return
	if _end_hint and (Input.is_action_just_pressed("interact") or not world.hint_btn.visible or (GameUI.autoplay and kill_count >= 6)):
		_finish(true)
		return
	var tb: Object = _opts.get("time_box", null)
	if tb:
		var tl: float = float(tb.get("time_left")) - dt
		tb.set("time_left", tl)
		var lbl: Variant = tb.get("_timer_lbl")
		if lbl is Label and is_instance_valid(lbl):
			(lbl as Label).text = "倒计时 %d:%02d   击杀 %d" % [int(tl) / 60, int(tl) % 60, kill_count]
		if tl <= 0.0:
			_finish(true)
			return
	if bool(_opts.get("respawn", false)):
		var want := mini(1 + kill_count / 4, 4)
		if alive < want:
			_respawn_t -= dt
			if _respawn_t <= 0.0:
				_respawn_t = 1.0
				_spawn_unit(units.size(), 1, 0.3, true)
	elif alive == 0 and not _explore and not me.dead:
		# let the last death animation and numbers play out
		_clear_t += dt
		if _clear_t > 0.9:
			_finish(true)
		return
	if GameUI.autoplay:
		if _explore and time > 2.0:
			_finish(true)
		elif time > 90.0:
			_finish(true)


func _finish(won: bool) -> void:
	if _done:
		return
	_done = true
	_won = won
	_paused = false
	if won and not _explore:
		world.ui.toast("战斗胜利")


# ---------------------------------------------------------------------------
# heroine
# ---------------------------------------------------------------------------

func _hero_tick(dt: float) -> Vector2:
	me.flash -= dt
	me.invuln -= dt
	me.stun -= dt
	me.hp = GS.health
	if me.dead:
		me.state_t -= dt
		if me.state_t <= 0.0:
			_finish(false)
		return Vector2.ZERO
	if GS.health <= 0.0:
		_hero_die()
		return Vector2.ZERO
	if _explore:
		_explore_scan()
	var fig := me.figure
	match me.state:
		"roll":
			me.state_t -= dt
			if me.state_t <= 0.0:
				me.set_state("idle")
			return me.aim * 2.4 / 0.35
		"use":
			me.state_t -= dt
			if me.state_t <= 0.0:
				me.set_state("idle")
			return Vector2.ZERO
		"saw":
			_saw_tick(dt)
			return Vector2.ZERO
	if me.stun > 0.0:
		_cancel_windup()
		return Vector2.ZERO
	var kb := _kb_dir()
	match me.state:
		"windup":
			if kb != Vector2.ZERO:
				_cancel_windup()
			else:
				me.state_t -= dt
				if me.target and not me.target.dead:
					me.facing = me.dir_to(me.target)
				if me.state_t <= 0.0:
					_hero_strike()
				return Vector2.ZERO
		"swing":
			me.state_t -= dt
			if me.state_t <= 0.0:
				me.set_state("idle")
			elif kb == Vector2.ZERO:
				return Vector2.ZERO
	me.cd -= dt
	var spd := CombatRules.move_speed()
	# direct keyboard steering overrides orders
	if kb != Vector2.ZERO:
		_order = {}
		me.facing = kb
		fig.play(&"walk")
		return kb * spd
	# a kick waiting for its target to come into reach
	if _pending_kick:
		_pending_kick_t -= dt
		var kt := me.target if me.target and not me.target.dead else _nearest(me, 3.0)
		if kt == null or _pending_kick_t <= 0.0:
			_pending_kick = false
			if kt == null:
				_do_kick(null)
		elif me.dist(kt) <= 1.25:
			_pending_kick = false
			_do_kick(kt)
			return Vector2.ZERO
		else:
			me.facing = me.dir_to(kt)
			fig.play(&"run")
			return me.facing * spd
	var kind: String = _order.get("kind", "")
	if kind == "move":
		var p: Vector2 = _order["p"]
		var to := p - me.pos()
		if to.length() < 0.12:
			_order = {}
		else:
			me.facing = to.normalized()
			fig.play(&"walk")
			return to.normalized() * spd * clampf(to.length() * 3.0, 0.4, 1.0)
	# attack: the ordered target, or (aggressive stance) whoever is close
	var t: Combatant = null
	if kind == "attack":
		t = _order["u"] as Combatant
		if t == null or t.dead:
			_order = {}
			t = _nearest(me, 5.0)
			if t:
				_order = {"kind": "attack", "u": t}
	if t == null and not _explore:
		t = _nearest(me, 3.5)
	me.target = t
	if t:
		var reach: float = _weapon["range"]
		var d := me.dist(t)
		me.facing = me.dir_to(t)
		if d > reach + 0.15:
			fig.play(&"run" if d > 2.5 else &"walk")
			return me.facing * spd
		if me.cd <= 0.0:
			me.cd = CombatRules.attack_interval(_weapon, t.vs)
			me.set_state("windup", CombatRules.HERO_WINDUP)
			fig.play(&"attack", true)
			CombatRules.add_fatigue(0.05)
			return Vector2.ZERO
	if me.state == "idle" and fig.anim != &"idle":
		fig.play(&"idle")
	return Vector2.ZERO


func _cancel_windup() -> void:
	if me.state == "windup":
		me.set_state("idle")
		me.cd = 0.0


func _hero_strike() -> void:
	me.set_state("swing", 0.15)
	Sfx.play("swing", 0.5, 0.12)
	var t := me.target
	var reach: float = _weapon["range"]
	if t == null or t.dead or me.dist(t) > reach + 0.45:
		return
	if _rng.randf() > CombatRules.hit_chance(float(t.prof.get("eva", 0.0)), t.vs):
		float_text(t, "未命中", Color(0.7, 0.7, 0.7))
		return
	var dmg := CombatRules.hero_damage(_weapon, t.vs, _rng)
	var crit := _rng.randf() < CombatRules.crit_chance(_weapon, t.vs)
	if crit:
		dmg *= 1.8
	if t.act == "charge" and t.stun > 0.0:
		dmg *= 1.5
	var wid: String = _weapon["id"]
	var dir := me.dir_to(t)
	if wid == "pink_chainsaw":
		me.saw_left = int(_weapon.get("saw_ticks", 4))
		me.saw_t = 0.0
		me.aim = Vector2(dmg * float(_weapon.get("saw_each", 0.3)), 1.0 if crit else 0.0)
		me.set_state("saw", 0.6)
		apply_stun(t, 0.7, true)
		return
	var knock := 1.2 / t.mass
	var stun := 0.15 + 0.5 * dmg / t.max_hp
	if wid == "monkey_staff":
		knock = float(_weapon.get("knock", 4.0)) / t.mass
		if _rng.randf() < float(_weapon.get("stun_chance", 0.15)):
			stun = 1.0
			float_text(t, "眩晕", Color(1, 1, 0.6))
	damage_monster(t, dmg, crit, dir * knock, stun)
	if wid == "poison_dagger" and not t.dead:
		if t.poison.size() < 3:
			t.poison.append([float(_weapon.get("poison", 2.0)), 5.0])
		else:
			(t.poison[0] as Array)[1] = 5.0
	var cleave: float = _weapon.get("cleave", 0.0)
	if cleave > 0.0:
		for o in units:
			if o == t or o.dead:
				continue
			if me.dist(o) <= reach + 0.3 and me.dir_to(o).dot(dir) > cos(deg_to_rad(50)):
				damage_monster(o, dmg * cleave, false, me.dir_to(o) * knock, 0.2)
				break
	var thorns: float = t.prof.get("thorns", 0.0)
	if thorns > 0.0 and wid != "monkey_staff":
		GS.stat_add("health", -thorns, true)
		float_text(me, "被刺 -%d" % int(thorns), Color(1, 0.5, 0.4))


func _saw_tick(dt: float) -> void:
	me.state_t -= dt
	me.saw_t -= dt
	var t := me.target
	_saw_shake = 0.2
	if me.saw_t <= 0.0 and me.saw_left > 0:
		me.saw_left -= 1
		me.saw_t = 0.15
		if t and not t.dead and me.dist(t) <= float(_weapon["range"]) + 0.5:
			apply_stun(t, 0.3, true)
			damage_monster(t, me.aim.x, me.aim.y > 0.0, me.dir_to(t) * 0.4, 0.0)
			shake(2.0, 0.1)
	if me.state_t <= 0.0 or me.saw_left <= 0 and me.saw_t <= 0.0:
		me.set_state("idle")


func _do_kick(t: Combatant) -> void:
	_kick_cd = CombatRules.kick_cooldown()
	me.set_state("swing", 0.35)
	me.figure.play(&"kick", true)
	Sfx.play("kick", 0.8)
	CombatRules.add_fatigue(0.15)
	if t == null:
		return
	var dir := me.dir_to(t)
	me.facing = dir
	# a monster already on the outer half gets steered towards the fog
	if absf(t.l) > 2.0:
		dir = (dir + Vector2(0, signf(t.l)) * 0.35).normalized()
	var imp := CombatRules.kick_impulse(t.mass, t.vs)
	float_text(t, "踢！", Color(1, 1, 1), 16)
	damage_monster(t, CombatRules.kick_damage(t.vs), false, dir * imp, 1.0, true)
	_hitstop = 0.07
	shake(4.0, 0.2)


func _start_roll(d: Vector2) -> void:
	if _roll_cd > 0.0 or me.state == "roll" or me.dead:
		return
	Sfx.play("dodge", 0.6)
	if d == Vector2.ZERO:
		var n := _nearest(me, 4.0)
		d = -me.dir_to(n) if n else me.facing
	_cancel_windup()
	_pending_kick = false
	_roll_cd = 2.5
	me.aim = d.normalized()
	me.facing = me.aim
	me.set_state("roll", 0.35)
	me.invuln = 0.4
	me.figure.play(&"run", true)
	CombatRules.add_fatigue(0.4)


func _use_item(i: int) -> void:
	var items := CombatRules.hotbar_items()
	if i < 0 or i >= items.size():
		return
	if _item_cd > 0.0:
		float_text(me, "等一下", Color(0.7, 0.7, 0.7))
		return
	var it: Dictionary = items[i]
	if CombatRules.use_item(String(it["id"])):
		_item_cd = 1.5
		_cancel_windup()
		me.set_state("use", 0.6)
		me.figure.play(&"idle")
		float_text(me, "%s  健康+%d" % [String(it["name"]), int(float(it["heal"]))], UITheme.GREEN)
		if is_instance_valid(hud):
			hud.refresh_items()


func _hero_die() -> void:
	me.dead = true
	me.set_state("dead", 1.2)
	me.figure.play(&"die", true)
	float_text(me, "倒下了……", Color(1, 0.3, 0.3), 16)
	Sfx.play("player_down", 1.0, 0.0)
	shake(5.0, 0.4)


## A monster's blow reaches the heroine (after its wind-up).
func monster_hit(u: Combatant, mult: float, knock: float, stun_t: float) -> void:
	if me.dead or _suspended:
		return
	if me.invuln > 0.0 or me.state == "roll":
		float_text(me, "躲开", Color(0.7, 0.9, 1.0))
		return
	if _rng.randf() < CombatRules.dodge_chance(u.vs):
		float_text(me, "闪避", Color(0.7, 0.9, 1.0))
		return
	var dmg := CombatRules.damage_taken(u.atk, mult, _rng, u.vs)
	GS.stat_add("health", -dmg, true)
	Sfx.play("player_hurt", 0.8)
	float_text(me, "-%.1f" % dmg, Color(1, 0.3, 0.25), 14 if mult >= 1.5 else 12)
	me.flash = 0.08
	me.push += u.dir_to(me) * knock
	if stun_t > 0.0:
		me.stun = maxf(me.stun, stun_t)
		_cancel_windup()
		me.figure.play(&"hurt", true)
		_hitstop = 0.05
	if world.screen:
		world.screen.flash(Color(1, 0, 0), 0.25 if mult < 1.5 else 0.4, 0.15)
	shake(1.5 + mult * 1.5, 0.15)
	if not _autopaused and GS.health < 30.0 and GS.health > 0.0 and not GameUI.autoplay:
		_autopaused = true
		set_paused(true)
		world.ui.toast("健康危险！已自动暂停——吃药(1-4)、翻滚或撤退")


func _autoplay_brain() -> void:
	if me.dead or me.state in ["roll", "use", "saw"]:
		return
	if GS.health < 35.0 and _item_cd <= 0.0 and CombatRules.hotbar_items().size() > 0:
		_use_item(0)
		return
	# roll away from telegraphed blows aimed at her
	if _roll_cd <= 0.0:
		for u in units:
			if u.dead:
				continue
			var danger := false
			if u.state == "windup" and u.act in ["slam", "charge"] and u.dist(me) < 4.0:
				danger = true
			elif u.state == "charge" and u.dist(me) < 2.5:
				danger = true
			if danger:
				var to := u.dir_to(me)
				_start_roll(Vector2(-to.y, to.x) if me.l * to.x < 0.0 else Vector2(to.y, -to.x))
				return
	var n := _nearest(me, 99.0)
	if n == null:
		return
	if _kick_cd <= 0.0 and me.dist(n) < 1.25 and absf(n.l) > 3.0 and not _pending_kick:
		_pending_kick = true
		_pending_kick_t = 1.0
		me.target = n
	if _order.is_empty() or (_order.get("kind", "") == "attack" and (_order["u"] as Combatant).dead):
		order_attack(n)


# ---------------------------------------------------------------------------
# damage, death
# ---------------------------------------------------------------------------

func apply_stun(u: Combatant, t: float, force := false) -> void:
	if not force and u.mass >= 1.3 and u.state in ["windup", "charge"]:
		return
	u.stun = maxf(u.stun, t)


func damage_monster(u: Combatant, dmg: float, crit: bool, push: Vector2, stun: float, force_stun := false) -> void:
	if u.dead:
		return
	u.hp -= dmg
	Sfx.play("hit_crit" if crit else "hit", 0.9 if crit else 0.7, 0.15)
	u.flash = 0.08
	u.push += push
	if stun > 0.0:
		apply_stun(u, stun, force_stun)
	if crit:
		float_text(u, "暴击 %d" % int(round(dmg)), Color(1, 0.85, 0.2), 17)
		_hitstop = maxf(_hitstop, 0.06)
		shake(3.0, 0.12)
	else:
		float_text(u, str(int(round(maxf(dmg, 1.0)))), Color(1, 1, 1))
	if u.figure and u.hp > 0.0 and stun > 0.25:
		u.figure.play(&"hurt", true)
	if u.hp <= 0.0:
		_kill(u)


func _tick_poison(u: Combatant, dt: float) -> void:
	if u.poison.is_empty():
		return
	var total := 0.0
	for p in u.poison:
		var pa := p as Array
		pa[1] = float(pa[1]) - dt
		total += float(pa[0])
	u.poison = u.poison.filter(func(p: Array) -> bool: return float(p[1]) > 0.0)
	u.hp -= total * dt
	if int(time * 2.0) != int((time - dt) * 2.0):
		float_text(u, "毒 %d" % maxi(int(total * 0.5), 1), Color(0.4, 1.0, 0.35), 11)
	if u.hp <= 0.0:
		_kill(u)


func _kill(u: Combatant) -> void:
	if u.dead:
		return
	u.dead = true
	u.set_state("dead")
	Sfx.play("die_" + u.id if Sfx.has("die_" + u.id) else "monster_die", 0.8)
	release_token(u)
	u.poison.clear()
	float_text(u, "击杀 " + u.name, UITheme.SYS, 13)
	if u.figure:
		u.figure.play(&"die", true)
		u.figure.tint = Color(1, 1, 1)
		u.figure.z_index = -1
	_count_kill(u)
	var drop: Dictionary = u.def.get("drop", {})
	var coins := float(u.def.get("coins", 0))
	if not drop.is_empty() or coins > 0.0:
		_loot.append({"p": u.pos(), "drop": drop, "coins": coins, "t": 0.0})
	if _order.get("kind", "") == "attack" and _order.get("u") == u:
		_order = {}


func _fog_kill(u: Combatant) -> void:
	u.dead = true
	Sfx.play("fog_swallow", 0.9)
	u.fogged = true
	u.set_state("dead")
	release_token(u)
	float_text(u, "被黑雾吞没", Color(0.75, 0.75, 1.0), 14)
	GS.flags["fog_kills"] = int(GS.flags.get("fog_kills", 0)) + 1
	_count_kill(u)
	_give_loot({"drop": u.def.get("drop", {}), "coins": float(u.def.get("coins", 0))})
	if u.figure:
		var f := u.figure
		var tw := f.create_tween().set_parallel(true)
		tw.tween_property(f, "modulate", Color(0, 0, 0, 0), 0.7)
		tw.tween_property(f, "position", f.position + RM.dir_to_screen(Vector2(0, signf(u.l))) * 1.2, 0.7)
	shake(3.0, 0.2)


func _count_kill(u: Combatant) -> void:
	kill_count += 1
	GS.flags["kills_" + u.id] = int(GS.flags.get("kills_" + u.id, 0)) + 1


func _give_loot(lt: Dictionary) -> void:
	var drop: Dictionary = lt.get("drop", {})
	if not drop.is_empty():
		GS.give_all(drop)
	var coins: float = lt.get("coins", 0.0)
	if coins > 0.0:
		GS.coins += coins
		GS.changed.emit("coins")


# ---------------------------------------------------------------------------
# monsters: shared helpers for MonsterAI
# ---------------------------------------------------------------------------

func take_token(u: Combatant) -> bool:
	if u.token:
		return true
	_tokens = _tokens.filter(func(o: Combatant) -> bool: return not o.dead and o.token)
	if _tokens.size() >= CombatRules.MAX_ATTACKERS:
		return false
	u.token = true
	_tokens.append(u)
	return true


func release_token(u: Combatant) -> void:
	u.token = false
	_tokens.erase(u)


func tokens_full() -> bool:
	return _tokens.size() >= CombatRules.MAX_ATTACKERS


func spawn_projectile(u: Combatant, dir: Vector2, spd: float) -> void:
	_projectiles.append({"p": u.pos() + dir * 0.4, "v": dir * spd, "t": 2.2, "from": u})


func dust(p: Vector2, r: float) -> void:
	_dust.append([p, r, 0.4])


func _anim_monster(u: Combatant, v: Vector2) -> void:
	var f := u.figure
	if f == null:
		return
	f.tint = Color(1, 1, 1)
	if u.state == "windup":
		f.tint = Color(1.6, 0.55, 0.5) if int(u.state_t * 12.0) % 2 == 0 else Color(1, 1, 1)
	elif u.stun > 0.0:
		pass
	elif u.state == "charge":
		f.play(&"walk")
	elif v.length() > 0.2:
		f.play(&"walk")
	elif u.state in ["idle", "move"]:
		f.play(&"idle")
	f.face(u.facing)


func _nearest(from: Combatant, r: float) -> Combatant:
	var best: Combatant = null
	var bd := r
	for u in units:
		if u.dead:
			continue
		var d := from.dist(u)
		if d < bd:
			bd = d
			best = u
	return best


# ---------------------------------------------------------------------------
# movement
# ---------------------------------------------------------------------------

func _move(u: Combatant, v: Vector2, dt: float) -> void:
	u.s += (v.x + u.push.x) * dt
	u.l += (v.y + u.push.y) * dt
	u.push = u.push.move_toward(Vector2.ZERO, CombatRules.FRICTION * dt)
	if _clamp_unit(u) and u.state == "charge" and not u.hero:
		# ran into the edge of the screen: the charge stops there
		u.travelled = 99.0


func _separate() -> void:
	var all: Array[Combatant] = [me]
	for u in units:
		if not u.dead:
			all.append(u)
	for i in all.size():
		for j in range(i + 1, all.size()):
			var a := all[i]
			var b := all[j]
			if a.state == "charge" or b.state == "charge" or a.state == "roll" or b.state == "roll":
				continue
			var d := Vector2(b.s - a.s, b.l - a.l)
			var need := (a.size + b.size) * 0.75
			var len := d.length()
			if len >= need:
				continue
			var n := d / len if len > 0.001 else Vector2(0, 1)
			var over := need - len
			var wa := 0.25 if a.hero else 0.5
			var wb := 0.25 if b.hero else 0.5
			a.s -= n.x * over * wa
			a.l -= n.y * over * wa
			b.s += n.x * over * wb
			b.l += n.y * over * wb


func _tick_projectiles(dt: float) -> void:
	for pr in _projectiles:
		var d := pr as Dictionary
		var p: Vector2 = d["p"]
		var v: Vector2 = d["v"]
		p += v * dt
		d["p"] = p
		d["t"] = float(d["t"]) - dt
		if Vector2(me.s, me.l).distance_to(p) < 0.45 and not me.dead:
			monster_hit(d["from"] as Combatant, 1.0, 1.0, 0.0)
			d["t"] = 0.0
		elif absf(p.y) > RM.HALF:
			d["t"] = 0.0
	_projectiles = _projectiles.filter(func(d: Dictionary) -> bool: return float(d["t"]) > 0.0)


func _tick_loot(dt: float) -> void:
	for lt in _loot.duplicate():
		var d := lt as Dictionary
		d["t"] = float(d["t"]) + dt
		var p: Vector2 = d["p"]
		if not me.dead and Vector2(me.s, me.l).distance_to(p) < 1.0 and float(d["t"]) > 0.3:
			_give_loot(d)
			float_text(me, "拾取", UITheme.GOLD, 11)
			_loot.erase(lt)


func _tick_fx(dt: float) -> void:
	for f in _floaters:
		(f as Array)[3] = float(f[3]) - dt
	_floaters = _floaters.filter(func(f: Array) -> bool: return float(f[3]) > 0.0)
	for du in _dust:
		(du as Array)[2] = float(du[2]) - dt
	_dust = _dust.filter(func(du: Array) -> bool: return float(du[2]) > 0.0)
	if me.figure:
		me.figure.tick(dt)
	for u in units:
		if u.figure:
			u.figure.tick(dt)


func _place() -> void:
	if me and me.figure:
		me.figure.position = _screen(me.s, me.l)
		me.figure.face(me.facing)
	for u in units:
		if u.figure and not u.fogged:
			u.figure.position = _screen(u.s, u.l)


# ---------------------------------------------------------------------------
# feedback
# ---------------------------------------------------------------------------

func float_text(u: Combatant, text: String, c: Color, size := 12) -> void:
	var h := (u.figure.top() if u.figure else 60.0) / RM.UP
	_floaters.append([Vector2(u.s, u.l) + Vector2(_rng.randf_range(-0.15, 0.15), 0), text, c, 1.0, size, h])


func shake(amp: float, t: float) -> void:
	if amp >= _shake_amp or _shake_t <= 0.0:
		_shake_amp = amp
	_shake_t = maxf(_shake_t, t)


func _update_shake(dt: float) -> void:
	_shake_t -= dt
	_saw_shake -= dt
	var off := Vector2.ZERO
	if _shake_t > 0.0 and not _paused:
		off = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * _shake_amp * clampf(_shake_t * 6.0, 0.0, 1.0)
	elif _saw_shake > 0.0 and not _paused:
		off = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 1.2
	_set_shake_offset(off.round())


func _set_shake_offset(off: Vector2) -> void:
	if world == null:
		return
	for n: Node2D in [world.ents, world.ground, world.fx_layer]:
		if is_instance_valid(n):
			n.position = off
	if is_instance_valid(_ground):
		_ground.position = off
	position = off


# ---------------------------------------------------------------------------
# explore (下车徒步)
# ---------------------------------------------------------------------------

func _explore_scan() -> void:
	_near_thing = null
	var bd := 1.4
	for t in world.things:
		if not is_instance_valid(t) or t.interact == "" or t.used or not t.visible:
			continue
		var d := Vector2(t.s - me.s, t.l - me.l).length()
		if d < bd:
			bd = d
			_near_thing = t
	_near_car = Vector2(world.cam_s - me.s, world.veh_l - me.l).length() < 1.8


func explore_interact() -> void:
	if _done or _suspended:
		return
	if _near_thing:
		_interact_thing(_near_thing)
	elif _near_car:
		get_on()


func get_on() -> void:
	_finish(true)


func _interact_thing(t: RoadThing) -> void:
	_order = {}
	me.set_state("idle")
	me.facing = Vector2(t.s - me.s, t.l - me.l).normalized()
	_suspend(true)
	await world._use(t)
	if not is_instance_valid(self) or _done:
		return
	_suspend(false)
	if GS.health <= 0.0:
		_finish(false)


func near_thing() -> RoadThing:
	return _near_thing


func near_car() -> bool:
	return _near_car


func is_explore() -> bool:
	return _explore


# ---------------------------------------------------------------------------
# drawing: bars, numbers, projectiles (above) / rings, telegraphs (ground)
# ---------------------------------------------------------------------------

func _draw() -> void:
	if world == null or _suspended:
		return
	var f := UITheme.font()
	for u in units:
		if u.dead or u.figure == null:
			continue
		var p := _screen(u.s, u.l) + Vector2(0, -u.figure.top() - 6)
		var w := clampf(20.0 + u.max_hp * 0.4, 24.0, 44.0)
		draw_rect(Rect2(p + Vector2(-w / 2 - 1, -1), Vector2(w + 2, 5)), Color(0, 0, 0, 0.85))
		draw_rect(Rect2(p + Vector2(-w / 2, 0), Vector2(w * clampf(u.hp / u.max_hp, 0, 1), 3)), Color(0.4, 0.95, 0.35) if not u.poison.is_empty() else Color(0.9, 0.15, 0.1))
		if u.state == "windup":
			_label(f, p + Vector2(0, -6), "!", Color(1, 0.25, 0.2), 16)
		elif u.stun > 0.4:
			_label(f, p + Vector2(0, -6), "✶", Color(1, 1, 0.5), 12)
		if u == _hover or u == me.target:
			_label(f, p + Vector2(0, -20), u.name, Color(1, 0.9, 0.75), 12)
	for pr in _projectiles:
		var d := pr as Dictionary
		var pp: Vector2 = d["p"]
		var sp := _screen(pp.x, pp.y, 0.7)
		draw_circle(sp, 6.0, Color(0.05, 0.05, 0.05))
		draw_circle(sp, 4.5, Color(0.55, 1.0, 0.4))
		draw_circle(sp + Vector2(-1.5, -1.5), 1.5, Color(1, 1, 1))
	for fl in _floaters:
		var a := fl as Array
		var rp: Vector2 = a[0]
		var t: float = a[3]
		var sz: int = a[4]
		var hh: float = a[5]
		var age := 1.0 - t
		var p2 := _screen(rp.x, rp.y, hh) + Vector2(0, -8 - 34.0 * age)
		var pop := 1.0 + 0.5 * maxf(0.0, 1.0 - age * 8.0)
		var c: Color = a[2]
		c.a = clampf(t * 2.5, 0, 1)
		_label(f, p2, String(a[1]), c, int(sz * pop))


func _label(f: Font, p: Vector2, text: String, c: Color, size: int) -> void:
	size = UITheme.wfs(size)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var q := p - Vector2(w / 2, 0)
	draw_string_outline(f, q, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(0, 0, 0, c.a))
	draw_string(f, q, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)


func _ring(c: Vector2, r: float, col: Color, width := 2.0, filled := false) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var t := TAU * i / 24.0
		pts.append(_screen(c.x + cos(t) * r, c.y + sin(t) * r))
	if filled:
		draw_colored_polygon_on(_ground, pts, col)
	else:
		_ground.draw_polyline(pts, col, width)


static func draw_colored_polygon_on(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	var p2 := pts.duplicate()
	p2.remove_at(p2.size() - 1)
	ci.draw_colored_polygon(p2, col)


func _draw_ground() -> void:
	if world == null or _suspended:
		return
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 150.0)
	# loot glints
	for lt in _loot:
		var p: Vector2 = (lt as Dictionary)["p"]
		var sp := _screen(p.x, p.y)
		_ground.draw_circle(sp, 5.0 + pulse * 2.0, Color(1, 0.85, 0.3, 0.35))
		_ground.draw_circle(sp, 3.0, Color(1, 0.95, 0.6))
	for du in _dust:
		var a := du as Array
		var dp: Vector2 = a[0]
		var r: float = a[1]
		var k := 1.0 - float(a[2]) / 0.4
		_ring(dp, r * (0.6 + k * 0.6), Color(0.85, 0.8, 0.7, 1.0 - k), 3.0)
	# the heroine's own ring so she's easy to spot
	if not me.dead:
		_ring(me.pos(), 0.45, Color(1, 0.55, 0.75, 0.8), 2.0)
	# move order marker
	if _order.get("kind", "") == "move":
		var mp: Vector2 = _order["p"]
		var c := _screen(mp.x, mp.y)
		var col := Color(0.4, 1, 0.5, 0.9)
		_ground.draw_line(c + Vector2(-6, -3), c + Vector2(6, 3), col, 2.0)
		_ground.draw_line(c + Vector2(-6, 3), c + Vector2(6, -3), col, 2.0)
		_ring(mp, 0.25 + pulse * 0.1, col, 1.5)
	for u in units:
		if u.dead:
			continue
		if u == me.target:
			_ring(u.pos(), u.size + 0.3, Color(1, 0.85, 0.2, 0.9), 2.0)
		elif u == _hover:
			_ring(u.pos(), u.size + 0.3, Color(1, 1, 1, 0.6), 1.5)
		if u.state == "windup":
			_telegraph(u)
	if _paused and me.target and not me.target.dead:
		_ground.draw_line(_screen(me.s, me.l), _screen(me.target.s, me.target.l), Color(1, 0.85, 0.2, 0.6), 1.5)


func _telegraph(u: Combatant) -> void:
	var wind: float = u.prof.get("windup", 0.4)
	if u.act == "charge":
		wind *= 2.0
	var prog := clampf(1.0 - u.state_t / maxf(wind, 0.01), 0.0, 1.0)
	var red := Color(1, 0.15, 0.1, 0.25 + 0.35 * prog)
	match u.act:
		"slam":
			var r: float = u.prof.get("slam_r", 1.4)
			_ring(u.aim, r, Color(1, 0.15, 0.1, 0.9), 2.0)
			_ring(u.aim, r * prog, red, 2.0, true)
		"charge", "lunge":
			var ln: float = u.prof.get("charge_len", 7.0) if u.act == "charge" else float(u.prof.get("lunge", 1.5))
			var side := Vector2(-u.aim.y, u.aim.x) * (u.size * 0.8)
			var a := u.pos()
			var b := a + u.aim * ln * (0.3 + 0.7 * prog)
			var poly := PackedVector2Array([_screen(a.x + side.x, a.y + side.y), _screen(b.x + side.x, b.y + side.y),
					_screen(b.x - side.x, b.y - side.y), _screen(a.x - side.x, a.y - side.y)])
			_ground.draw_colored_polygon(poly, red)
		"shoot":
			var e := u.pos() + u.aim * 4.5
			_ground.draw_dashed_line(_screen(u.s, u.l), _screen(e.x, e.y), Color(0.6, 1, 0.4, 0.7), 2.0, 6.0)
		_:
			var reach: float = u.prof.get("reach", 0.8)
			_ring(u.pos(), reach + 0.2, red, 2.0)
