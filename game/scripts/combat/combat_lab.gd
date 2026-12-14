extends Node
## Combat test bench (autoplay): every monster type with several weapons,
## explore mode opening a box with a monster inside (nested battle), and the
## dungeon finish arena (respawn + time_box + end_prompt).
##   godot --headless --path game res://scripts/combat/combat_lab.tscn
##   godot --path game res://scripts/combat/combat_lab.tscn -- shots <dir>   (windowed, saves PNGs)

var main: Node
var shots := ""
var fails := 0
var only := ""


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() >= 2 and a[0] == "shots":
		shots = a[1]
	if a.size() >= 2 and a[0] == "only":
		only = a[1]
	GameUI.autoplay = true
	GameMain.autostart = false
	var real := shots != "" or only != ""
	Engine.time_scale = 1.0 if real else 8.0
	Engine.physics_ticks_per_second = 60 if real else 30
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	GS.new_game()
	main._start(false)
	await get_tree().process_frame
	var w: RoadWorld = main.world
	w.state = "busy"
	w.speed = 0.0
	var weapons := ["", "machete", "poison_dagger", "monkey_staff", "pink_chainsaw", "dagger"]
	var ids := ["white_head", "rat*3", "bald_rat*2", "thorn_ball", "big_eye", "boar", "wolfdog*2", "green_hair*3"]
	var i := 0
	for id in ids:
		if only != "" and not String(id).begins_with(only):
			i += 1
			continue
		GS.health = 95.0
		GS.weapon = weapons[i % weapons.size()]
		i += 1
		var t0 := Time.get_ticks_msec()
		var fog0 := int(GS.flags.get("fog_kills", 0))
		if shots != "":
			_shot_later(w, "battle_%s" % String(id).get_slice("*", 0), 1.5, i == 1)
		if only != "":
			_trace(w)
		var won: bool = await w.battle(id, {"first_strike": i % 2 == 0})
		var ok := won and GS.health > 0.0
		if not ok:
			fails += 1
		print("[lab] %-14s weapon %-14s won %s  hp %.1f  fog %d  game %.1fs" % [id, GS.weapon, won, GS.health, int(GS.flags.get("fog_kills", 0)) - fog0, (Time.get_ticks_msec() - t0) / 1000.0 * Engine.time_scale])
		await get_tree().create_timer(0.2).timeout
	if only != "":
		get_tree().quit(1 if fails > 0 else 0)
		return
	# explore: a wood box with a rat inside, opened on foot
	GS.health = 95.0
	GS.weapon = "machete"
	var box := w.add_thing("box", "wood", 3.0, 1.0, {"monster": "rat", "loot": {"compressed_biscuit": 1}})
	var b := Battle.new()
	w.add_child(b)
	var nested := [false]
	var poke := func() -> void:
		await get_tree().physics_frame
		b.me.s = box.s - 0.6
		b.me.l = box.l
		b._explore_scan()
		print("[lab] explore near thing: ", b.near_thing() != null)
		nested[0] = b.near_thing() != null
		b.explore_interact()
	poke.call()
	if shots != "":
		_shot_later(w, "explore", 0.03)
	var t1 := Time.get_ticks_msec()
	var won2: bool = await b.run(w, "", {"explore": true})
	b.queue_free()
	var opened: bool = not is_instance_valid(box) or box.used
	print("[lab] explore won %s  box opened %s  biscuits %d  %.1fs" % [won2, opened, GS.count("compressed_biscuit"), (Time.get_ticks_msec() - t1) / 1000.0])
	if not (won2 and opened and nested[0]):
		fails += 1
	# dungeon finish arena
	GS.health = 95.0
	GS.weapon = "pink_chainsaw"
	var tb := DungeonRunner.new()
	tb.time_left = 40.0
	add_child(tb)
	var b2 := Battle.new()
	w.add_child(b2)
	if shots != "":
		_shot_later(w, "arena", 3.0)
	var won3: bool = await b2.run(w, "green_hair", {"respawn": true, "n": 1, "time_box": tb, "end_prompt": "冲线", "points_each": 20})
	print("[lab] arena won %s kills %d time_left %.1f hint %s" % [won3, b2.kill_count, tb.time_left, w.hint_btn.visible])
	if not won3 or b2.kill_count < 1 or w.hint_btn.visible:
		fails += 1
	b2.queue_free()
	tb.queue_free()
	print("[lab] DONE fails=%d  kills_green %s fog_kills %s" % [fails, GS.flags.get("kills_green_hair", 0), GS.flags.get("fog_kills", 0)])
	get_tree().quit(1 if fails > 0 else 0)


func _shot_later(w: RoadWorld, name: String, delay: float, pause := false) -> void:
	await get_tree().create_timer(delay).timeout
	var b: Battle = null
	for c in w.get_children():
		if c is Battle:
			b = c
	if pause and b:
		b.set_paused(true)
		b._redraw()
		await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("[lab] shot ", name)
	if pause and is_instance_valid(b):
		b.set_paused(false)


func _trace(w: RoadWorld) -> void:
	await get_tree().physics_frame
	var b: Battle = null
	for c in w.get_children():
		if c is Battle:
			b = c
	while is_instance_valid(b) and not b._done:
		var t := b.me.target
		var line := "[trace] t %.1f hero %s (%.1f,%.1f) cd %.2f hp %.0f" % [b.time, b.me.state, b.me.s - w.cam_s, b.me.l, b.me.cd, GS.health]
		for u in b.units:
			if not u.dead:
				line += " | %s %s d%.1f hp%.0f stun%.1f tok%s" % [u.id, u.state, u.dist(b.me), u.hp, u.stun, u.token]
		line += " tgt " + (t.id if t else "-")
		print(line)
		await get_tree().create_timer(1.0).timeout
