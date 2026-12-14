extends Node
## Headless autoplay: new game, drive day 1 (and further days if scripted).
##   godot --headless --path game res://tests/smoke_day.tscn -- [days]

var main: Node
var days := 1
var start := 1
var t0 := 0


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		days = int(a[0])
	if a.size() > 1:
		start = int(a[1])     # begin at this day (dev jump), run to `days`
	GameUI.autoplay = true
	GameMain.autostart = false
	Engine.time_scale = 8.0
	Engine.physics_ticks_per_second = 30
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var root := get_tree().root
	var story: Node = root.get_node("Story")
	story.scene_started.connect(func(id): print("> scene ", id))
	story.scene_finished.connect(func(id): if main.world: print("< scene %s  state %s speed %.1f veh_l %.1f things %d" % [id, main.world.state, main.world.speed, main.world.veh_l, main.world.things.size()]))
	root.get_node("GS").new_game()
	main._start(start == 1)
	if start > 1:
		await get_tree().process_frame
		await main.world.dev_goto_day(start)
	t0 = Time.get_ticks_msec()
	var gs: Node = root.get_node("GS")
	var chat: Node = root.get_node("Chat")
	var last_print := 0
	while gs.day <= days:
		await get_tree().process_frame
		for o in chat.offers.duplicate():
			var ok: bool = gs.has_all(o.get("want", {}))
			print("  [offer] %s from %s" % ["accept" if ok else "reject", o.get("from")])
			chat.resolve_offer(o, ok)
		if Time.get_ticks_msec() - last_print > 3000:
			last_print = Time.get_ticks_msec()
			print("-- day %d %s km %.1f/%d  hp %.0f fat %.0f  power %d  state %s  batt %.0f spd %.1f cruise %s auto %s story %s" % [gs.day, gs.clock_text(), gs.km_today, gs.km_required(), gs.health, gs.fatigue, gs.combat_power(), main.world.state if main.world else "-", gs.vehicle.get("charge", 0), main.world.speed, main.world.cruise, main.world.autodrive, story.running])
			if main.world and main.world.speed < 1.0:
				for t in main.world.things:
					if t.solid and absf(t.s - main.world.cam_s) < 8.0:
						print("     near: %s/%s s%+.1f l%.1f lane_l %.1f" % [t.kind, t.sub, t.s - main.world.cam_s, t.l, main.world.veh_l])
		if Time.get_ticks_msec() - t0 > 600000:
			print("TIMEOUT")
			break
	print("== END day %d  km_total %.1f  inv %s" % [gs.day, gs.km_total, gs.inv])
	print("titles ", gs.titles, " title ", gs.title, " nick ", gs.nick, " bag ", gs.bag_slots, " weapon ", gs.weapon, " look ", gs.vehicle)
	print("quests ", gs.quests)
	get_tree().quit()
