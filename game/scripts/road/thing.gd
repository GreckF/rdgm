class_name RoadThing
extends Node2D
## Anything standing on the road: supply boxes, signs, traffic lights,
## station buildings, wrecks, nails, NPC cars, monsters. Uses a baked sprite
## set "prop_<kind>" / "mon_<kind>" when it exists, otherwise draws a
## procedural iso model so the game is playable before the art lands.

var kind := "box"          # box | sign | light | station | wreck | nails | car | monster | rock | gate
var sub := ""              # box tier, monster id, station id, sign text …
var s := 0.0               # road position (metres)
var l := 0.0
var data := {}             # spawn command / event data
var interact := ""         # prompt text when the vehicle is alongside ("" = none)
var used := false
var solid := false         # blocks the lane (vehicle must change lane or stop)
var label := ""
var color := Color(0.5, 0.4, 0.3)
var light_state := "green" # traffic lights
var light_t := 0.0
var sprite: Node2D
# NPC vehicles (kind "npc"): their own speed, a name tag and a speech bubble
var npc_speed := 0.0
var follow := false        # match the player's speed (riding alongside)
var moving := false
var scripted := false      # placed by a story scene (traffic leaves it alone)
var bubble := ""
var bubble_t := 0.0
var _walk_dir := 1.0
var half_w := 0.5          # half width across the road (blocking check)
var _variants := {}        # depth-split art: variant -> its node (see _build_split)

const FACE_TOP := 1.0
const FACE_SIDE := 0.72
const FACE_END := 0.5


func setup(k: String, sub_: String, s_: float, l_: float, d: Dictionary = {}) -> RoadThing:
	kind = k
	sub = sub_
	s = s_
	l = l_
	data = d
	match kind:
		"box":
			interact = "开箱"
			color = {"wood": Color(0.55, 0.38, 0.2), "bronze": Color(0.6, 0.42, 0.2), "silver": Color(0.75, 0.78, 0.82)}.get(sub, Color(0.55, 0.38, 0.2))
			label = {"wood": "木箱", "bronze": "青铜箱", "silver": "白银箱"}.get(sub, "木箱")
		"station":
			interact = "进入"
			label = d.get("name", "站点")
			color = Color(0.4, 0.38, 0.34)
		"wreck":
			interact = d.get("prompt", "查看") if d.has("scene") or d.has("loot") else ""
			color = Color(0.3, 0.28, 0.27)
			label = d.get("name", "")
		"car":
			solid = true
			color = Color.from_string(d.get("color", "#6a7f96"), Color(0.4, 0.5, 0.6))
			label = d.get("name", "")
			if d.has("scene"):
				interact = d.get("prompt", "交谈")
		"rock":
			solid = true
			color = Color(0.35, 0.33, 0.3)
		"obs":
			solid = sub not in ["pothole", "oil"]
			half_w = {"bus": 2.6, "barrier": 1.0, "tree": 1.6, "car": 1.0, "cones": 0.9}.get(sub, 0.6)
			label = d.get("name", "")
		"light":
			light_t = float(d.get("red", 8.0))
			light_state = d.get("state", "red")
		"monster":
			color = Color.from_string(d.get("color", "#5a7a3a"), Color(0.35, 0.5, 0.25))
			label = DB.npc_name(sub) if DB.npcs.has(sub) else d.get("name", "")
			if label == "" and DB.monsters.has(sub):
				label = str(DB.monsters[sub].get("name", ""))
		"npc":
			color = Color.from_string(d.get("color", "#6a7f96"), Color(0.4, 0.5, 0.6))
			label = d.get("name", "")
			scripted = not d.has("parallel") and d.has("stage")
			if d.has("say"):
				say(str(d["say"]))
	if d.has("prompt"):
		interact = d["prompt"]
	_try_sprite()
	return self


func _try_sprite() -> void:
	var set_name := ""
	var layer := ""
	match kind:
		"box": set_name = "box_" + sub
		"monster": set_name = sub if RM.sprite_set(sub) else "mon_" + sub
		"npc": set_name = "veh_tri1" if sub == "tri" else "npc_" + sub
		"obs": set_name = "obs_" + sub
		"station": set_name = "st_" + sub
		"light":
			set_name = "ev_signal_gantry" if RM.sprite_set("ev_signal_gantry") else "traffic_light"
			layer = light_state
		"sign": set_name = "sign_station"
		"wreck": set_name = "sc_burnt_car" if sub == "burnt_car" else "wreck"
		"nails": set_name = kind
		"deco": set_name = sub
		"car": set_name = "npc_" + sub if sub != "" else ""
		"gate":
			set_name = "ev_race_gate"
			layer = sub if sub != "" else "finish"
		_: set_name = "prop_" + (sub if sub != "" else kind)
	# Big static props come depth-split when art/blender/split_props.py has
	# rendered them ("<set>_x"): every piece sorts where it stands.
	var sx := RM.sprite_set(set_name + "_x") if set_name != "" and kind not in ["monster", "npc"] else null
	if sx:
		_build_split(sx, layer)
		return
	var ss := RM.sprite_set(set_name)
	if ss == null:
		return
	var animated := ss.has_action(&"drive") or ss.has_action(&"walk") or ss.get_frame_count(&"idle") > 1
	if kind in ["monster", "npc"] or animated:
		var a := IsoActor.new()
		a.sprite_set = ss
		a.direction = 0
		a.shadow_opacity = 0.45
		sprite = a
		var looks := _looks(ss)
		if looks.size() > 1:
			# one colour layer per car (npc_sedan white/blue/red ...)
			var keep: String = str(data.get("look", looks[_hash() % looks.size()]))
			if sub == "tri":
				keep = "blue"
			var hide := PackedStringArray()
			for ly in ss.layers:
				if not str(ly).begins_with("_") and ly != keep:
					hide.append(ly)
			a.hidden_layers = hide
		if kind == "monster":
			# face down the road towards the player
			a.face(-RM.ALONG)
		elif kind == "car" and ss.has_action(&"drive"):
			a.play(&"drive")
		elif ss.has_action(&"idle"):
			a.play(&"idle")
	else:
		var p := IsoProp.new()
		p.sprite_set = ss
		var looks2 := _looks(ss)
		if layer == "" and looks2.size() > 1 and not ss.has_layer("base"):
			layer = looks2[_hash() % looks2.size()]       # obs_car teal/red, billboard ad_a/ad_b
		p.layer = layer if layer != "" else ("base" if ss.has_layer("base") else String(ss.layers[0]))
		p.occlusion_fade = kind in ["light", "sign", "deco"]
		sprite = p
		if ss.has_layer("roof"):
			# station canopy / roof: its own prop so it can fade when we drive under it
			var r := IsoProp.new()
			r.sprite_set = ss
			r.layer = "roof"
			r.occlusion_fade = true
			r.shadow_opacity = 0.0
			r.z_index = 1
			add_child(r)
	add_child(sprite)


## Depth-split prop: per variant a flat "ground" layer drawn under every actor
## and standing pieces "<v>.pNN" that are column-sorted by their own ground
## outline (IsoSlicedProp), plus the roof the same way. Pieces fade when the
## trike is behind them.
func _build_split(sx: IsoSpriteSet, want: String) -> void:
	y_sort_enabled = true
	var root := Node2D.new()
	root.y_sort_enabled = true
	sprite = root
	add_child(root)
	var groups := {}
	for ly in sx.layers:
		var n := str(ly)
		if n.begins_with("_") or n == "roof" or not n.contains("."):
			continue
		var v := n.get_slice(".", 0)
		if not groups.has(v):
			var g := Node2D.new()
			g.y_sort_enabled = true
			root.add_child(g)
			groups[v] = g
		var g2: Node2D = groups[v]
		if n.ends_with(".ground"):
			var p := IsoProp.new()
			p.sprite_set = sx
			p.layer = n
			p.occlusion_fade = false
			p.z_index = -8
			g2.add_child(p)
		else:
			var sp := IsoSlicedProp.new()
			sp.sprite_set = sx
			sp.layer = n
			sp.shadow_opacity = 0.0
			sp.strip_width = 24.0
			g2.add_child(sp)
	for v in groups:
		var g3: Node2D = groups[v]
		var has_ground := false
		for c in g3.get_children():
			if c is IsoProp:
				has_ground = true
		if not has_ground:
			# no flat layer: a shadow-only prop under everything
			var sh := IsoProp.new()
			sh.sprite_set = sx
			sh.layer = "_none"
			sh.z_index = -8
			g3.add_child(sh)
	_variants = groups
	if sx.has_layer("roof"):
		var r := IsoSlicedProp.new()
		r.sprite_set = sx
		r.layer = "roof"
		r.shadow_opacity = 0.0
		r.strip_width = 24.0
		root.add_child(r)
	var pick := want
	if not groups.has(pick):
		pick = "base" if groups.has("base") else ("main" if groups.has("main") else "")
	if pick == "" or not groups.has(pick):
		var looks: Array = groups.keys()
		looks.sort()
		pick = str(looks[_hash() % looks.size()])
	set_variant(pick)


## Show one variant of the art (traffic light state ...).
func set_variant(v: String) -> void:
	if _variants.has(v):
		for k in _variants:
			(_variants[k] as Node2D).visible = k == v
	elif sprite is IsoProp and (sprite as IsoProp).sprite_set.has_layer(v):
		(sprite as IsoProp).layer = v


func _looks(ss: IsoSpriteSet) -> Array:
	var out: Array = []
	for ly in ss.layers:
		var n := str(ly)
		if not n.begins_with("_") and n != "roof" and n != "rider":
			out.append(n)
	return out


func _hash() -> int:
	return absi(int(s * 7.0) + int(l * 13.0) + sub.hash())


func say(t: String, secs := 4.0) -> void:
	bubble = t
	bubble_t = secs
	queue_redraw()


func kind_name() -> String:
	var names := {"sedan": "轿车", "suv": "越野车", "ebike": "电动车", "bike": "自行车", "moto": "摩托车", "tractor": "拖拉机",
		"bigtruck": "大卡车", "van_silver": "银色面包车", "junk": "收破烂的三轮", "pickup": "皮卡", "minivan": "面包车",
		"etri": "电动三轮车", "tri": "三轮车"}
	if names.has(sub):
		return names[sub]
	return names.get(sub.get_slice("_", 0), "载具")


func _process(d: float) -> void:
	if bubble_t > 0.0:
		bubble_t -= d
		if bubble_t <= 0.0:
			bubble = ""
		queue_redraw()
	if kind == "npc":
		if sprite is IsoActor:
			(sprite as IsoActor).play(&"drive" if moving else &"idle")
		queue_redraw()
	if kind == "monster" and has_meta("cross"):
		# walking across the road in a queue; turn round at the fog line
		var sp: float = get_meta("cross_speed", 0.9)
		l += _walk_dir * sp * d
		if has_meta("exit"):
			if absf(l) > 9.0:
				modulate.a = maxf(0.0, modulate.a - d * 2.0)
		elif l > 8.5:
			_walk_dir = -1.0
		elif l < -8.5:
			_walk_dir = 1.0
		if sprite is IsoActor:
			(sprite as IsoActor).play(&"walk")
			(sprite as IsoActor).face(RM.ACROSS * _walk_dir)
		queue_redraw()
	if kind == "light":
		light_t -= d
		if light_t <= 0.0:
			light_state = "green" if light_state == "red" else "red"
			light_t = float(data.get("green" if light_state == "green" else "red", 10.0 if light_state == "green" else 8.0))
			set_variant(light_state)
		queue_redraw()


# ---------------------------------------------------------------------------
# procedural drawing (fallback art)
# ---------------------------------------------------------------------------

func _p(ds: float, dl: float, h: float) -> Vector2:
	return RM.to_screen(ds, dl, h)


## Axis-aligned box in local road space; draws the three faces the camera sees.
func box(s0: float, s1: float, l0: float, l1: float, h0: float, h1: float, c: Color) -> void:
	var top := PackedVector2Array([_p(s0, l0, h1), _p(s1, l0, h1), _p(s1, l1, h1), _p(s0, l1, h1)])
	var side := PackedVector2Array([_p(s0, l0, h0), _p(s1, l0, h0), _p(s1, l0, h1), _p(s0, l0, h1)])  # -l face
	var endf := PackedVector2Array([_p(s0, l0, h0), _p(s0, l1, h0), _p(s0, l1, h1), _p(s0, l0, h1)])  # -s face
	draw_colored_polygon(endf, c * FACE_END)
	draw_colored_polygon(side, c * FACE_SIDE)
	draw_colored_polygon(top, c * FACE_TOP)
	var edge := c.darkened(0.6)
	draw_polyline(PackedVector2Array([top[0], top[1], top[2], top[3], top[0]]), edge, 1.0)
	draw_line(side[0], side[1], edge)
	draw_line(side[0], side[3], edge)
	draw_line(side[1], side[2], edge)
	draw_line(endf[1], endf[2], edge)


func shadow(rs: float, rl: float, a := 0.35) -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var t := TAU * i / 16.0
		pts.append(_p(cos(t) * rs, sin(t) * rl, 0))
	draw_colored_polygon(pts, Color(0, 0, 0, a))


func _draw() -> void:
	if sprite:
		_draw_overlays()
		return
	match kind:
		"box":
			shadow(0.55, 0.45)
			box(-0.4, 0.4, -0.3, 0.3, 0.0, 0.5, color)
			# straps / plank lines
			var strap := color.darkened(0.45)
			box(-0.06, 0.06, -0.31, 0.31, 0.0, 0.52, strap)
			if sub == "silver":
				draw_circle(_p(0, -0.31, 0.3), 3, Color(1, 0.95, 0.7))
		"sign":
			box(-0.06, 0.06, -0.06, 0.06, 0.0, 2.2, Color(0.5, 0.5, 0.52))
			box(-0.05, 0.05, -1.3, 0.3, 1.6, 2.5, Color(0.12, 0.35, 0.2))
			var f := UITheme.font()
			var t: String = sub
			var p0 := _p(0, -1.2, 2.25)
			draw_string(f, p0 + Vector2(-4, 4), t, HORIZONTAL_ALIGNMENT_LEFT, 130, 12, Color(0.95, 0.95, 0.9))
		"light":
			# gantry pole on the right shoulder with a light box over the lane
			box(-0.1, 0.1, -0.1, 0.1, 0.0, 4.2, Color(0.42, 0.42, 0.45))
			box(-0.07, 0.07, -0.1, 3.6, 3.9, 4.1, Color(0.42, 0.42, 0.45))
			box(-0.15, 0.15, 1.2, 2.3, 3.5, 4.0, Color(0.1, 0.1, 0.1))
			var red := light_state == "red"
			draw_circle(_p(-0.16, 1.5, 3.75), 5, Color(1, 0.15, 0.1) if red else Color(0.25, 0.05, 0.05))
			draw_circle(_p(-0.16, 2.0, 3.75), 5, Color(0.2, 1, 0.3) if not red else Color(0.05, 0.2, 0.08))
			var f2 := UITheme.font()
			draw_string_outline(f2, _p(-0.16, 1.2, 4.3), str(ceili(light_t)), HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), 3, Color.BLACK)
			draw_string(f2, _p(-0.16, 1.2, 4.3), str(ceili(light_t)), HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), Color(1, 0.3, 0.2) if red else Color(0.4, 1, 0.5))
			# stop line across the lanes
			draw_line(_p(-0.3, -3.5, 0), _p(-0.3, 3.5, 0), Color(0.9, 0.9, 0.85), 3.0)
		"station":
			_draw_station()
			var f3 := UITheme.font()
			var pn := _p(0, -2.1, 3.9)
			var w := f3.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12)).x
			draw_string_outline(f3, pn - Vector2(w / 2, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), 4, Color.BLACK)
			draw_string(f3, pn - Vector2(w / 2, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), UITheme.GOLD)
		"wreck":
			shadow(1.6, 1.0)
			box(-1.4, 1.4, -0.8, 0.8, 0.2, 0.9, color)
			box(-0.6, 0.7, -0.7, 0.7, 0.9, 1.3, color.darkened(0.2))
			draw_circle(_p(-0.9, -0.85, 0.3), 5, Color(0.05, 0.05, 0.05))
			draw_circle(_p(0.9, -0.85, 0.3), 5, Color(0.05, 0.05, 0.05))
		"npc":
			_draw_npc()
		"obs":
			_draw_obs()
		"car":
			shadow(2.0, 1.0)
			box(-1.9, 1.9, -0.85, 0.85, 0.3, 1.0, color)
			box(-1.0, 0.8, -0.75, 0.75, 1.0, 1.5, color.lightened(0.15))
			box(-0.95, 0.75, -0.77, -0.74, 1.05, 1.45, Color(0.2, 0.3, 0.4))
			for ws in [-1.2, 1.2]:
				draw_circle(_p(ws, -0.87, 0.3), 6, Color(0.05, 0.05, 0.05))
		"rock":
			shadow(0.8, 0.7)
			box(-0.6, 0.5, -0.5, 0.6, 0.0, 0.7, color)
		"nails":
			for i in 14:
				var a := float(i) * 2.4
				var p := _p(sin(a) * 0.8, cos(a * 1.3) * 1.2, 0)
				draw_line(p, p + Vector2(2, -3), Color(0.75, 0.75, 0.8), 1.0)
		"gate":
			box(-0.2, 0.2, -4.6, -4.2, 0.0, 3.5, Color(0.5, 0.15, 0.15))
			box(-0.2, 0.2, 4.2, 4.6, 0.0, 3.5, Color(0.5, 0.15, 0.15))
			box(-0.2, 0.2, -4.6, 4.6, 3.2, 3.6, Color(0.5, 0.15, 0.15))
		"monster":
			shadow(0.5, 0.4)
			var sz: float = data.get("size", 0.5)
			var c := color
			box(-sz * 0.6, sz * 0.6, -sz * 0.5, sz * 0.5, 0.0, sz * 1.2, c)
			draw_circle(_p(sz * 0.2, -sz * 0.5, sz * 0.95), 2, Color(1, 0.2, 0.1))
			draw_circle(_p(-sz * 0.2, -sz * 0.5, sz * 0.95), 2, Color(1, 0.2, 0.1))
	_draw_label()
	_draw_bubble()


## A roadside service area: what stands on the lot depends on the station.
## (Baked art "st_<id>" replaces this.)  Origin = middle of the lot's road edge.
func _draw_station() -> void:
	var lit := Color(1, 1, 1)
	match sub:
		"junkyard":
			# wire fence, junk mountains, a crane and the office
			for i in 9:
				var fs := -8.0 + i * 2.0
				box(fs - 0.05, fs + 0.05, -7.6, -7.5, 0.0, 1.8, Color(0.35, 0.33, 0.3))
			box(-8.0, 8.0, -7.6, -7.55, 1.6, 1.7, Color(0.35, 0.33, 0.3))
			var junk := [[-6.0, -3.5, -6.5, -3.5, 1.8, Color(0.36, 0.3, 0.24)], [-2.5, 1.5, -7.0, -4.0, 2.6, Color(0.3, 0.32, 0.28)],
				[3.0, 6.5, -6.8, -4.2, 1.5, Color(0.42, 0.32, 0.22)]]
			for j in junk:
				box(j[0], j[1], j[2], j[3], 0.0, j[4] * 0.6, j[5])
				box(j[0] + 0.5, j[1] - 0.5, j[2] + 0.5, j[3] - 0.5, j[4] * 0.6, j[4], (j[5] as Color).lightened(0.08))
			box(1.8, 2.6, -2.4, -1.6, 0.0, 0.9, Color(0.5, 0.15, 0.12))          # crushed car
			box(5.2, 5.5, -6.0, -5.7, 0.0, 6.0, Color(0.7, 0.55, 0.15))          # crane mast
			box(1.5, 5.5, -5.95, -5.75, 5.6, 5.9, Color(0.7, 0.55, 0.15))        # jib
			box(-7.5, -4.5, -3.2, -1.2, 0.0, 2.6, Color(0.42, 0.44, 0.4))        # office
			box(-7.6, -4.4, -3.3, -1.1, 2.6, 2.8, Color(0.3, 0.3, 0.28))
			box(-6.6, -5.6, -1.25, -1.2, 0.0, 2.0, Color(0.12, 0.1, 0.08))
			box(-5.2, -4.7, -1.25, -1.2, 1.2, 1.9, Color(0.95, 0.85, 0.5))
			# green haze over the dump
			for i in 6:
				var hp := _p(-3.0 + i * 1.6, -5.5, 2.8 + sin(Time.get_ticks_msec() / 900.0 + i) * 0.3)
				draw_circle(hp, 22, Color(0.5, 0.85, 0.4, 0.08))
		"gas":
			# canopy on four posts over three pumps, a shop and a pylon sign
			for ps in [-4.5, 4.5]:
				for pl in [-1.6, -5.6]:
					box(ps - 0.15, ps + 0.15, pl - 0.15, pl + 0.15, 0.0, 3.6, Color(0.75, 0.75, 0.78))
			for i in 3:
				var px := -3.0 + i * 3.0
				box(px - 0.35, px + 0.35, -3.9, -3.3, 0.0, 1.5, Color(0.6, 0.25, 0.75))
				box(px - 0.3, px + 0.3, -3.92, -3.88, 0.9, 1.3, Color(0.9, 0.95, 1.0))
			box(-5.2, 5.2, -6.2, -1.0, 3.6, 4.0, Color(0.55, 0.2, 0.7))
			box(-5.2, 5.2, -1.05, -1.0, 3.6, 4.0, Color(0.95, 0.6, 1.0))         # neon edge
			box(-4.0, 4.0, -10.5, -7.0, 0.0, 3.0, Color(0.85, 0.82, 0.75))     # shop
			box(-1.5, 1.5, -7.05, -7.0, 0.3, 2.4, Color(0.95, 0.9, 0.6))
			box(6.5, 6.8, -2.0, -1.7, 0.0, 6.5, Color(0.5, 0.5, 0.55))         # pylon
			box(6.3, 7.0, -2.6, -1.1, 5.0, 6.8, Color(0.55, 0.2, 0.7))
		"monster_shop":
			# a timber shop with a glowing shelf window
			box(-3.5, 3.5, -7.0, -2.5, 0.0, 2.8, Color(0.48, 0.32, 0.18))
			box(-3.8, 3.8, -7.3, -2.2, 2.8, 3.2, Color(0.3, 0.2, 0.12))
			box(-3.0, 3.8, -7.3, -2.2, 3.2, 3.9, Color(0.36, 0.22, 0.14))
			box(-2.6, -0.4, -2.55, -2.5, 0.8, 2.3, Color(1.0, 0.75, 0.45))
			box(0.6, 1.8, -2.55, -2.5, 0.0, 2.2, Color(0.15, 0.1, 0.06))
			box(-1.2, 1.2, -2.3, -2.2, 3.3, 4.1, Color(0.95, 0.85, 0.95))
		_:
			box(-3.0, 3.0, -6.0, -2.0, 0.0, 3.0, color)
			box(-3.2, 3.2, -6.2, -1.8, 3.0, 3.3, color.darkened(0.3))
			box(-0.8, 0.8, -2.05, -2.0, 0.0, 2.2, Color(0.15, 0.12, 0.1))
			box(-2.6, -1.4, -2.05, -2.0, 1.2, 2.2, Color(0.9, 0.8, 0.45))
	var f3 := UITheme.font()
	var pn := _p(0, -3.0, 4.8)
	var w := f3.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16)).x
	draw_string_outline(f3, pn - Vector2(w / 2, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), 5, Color.BLACK)
	draw_string(f3, pn - Vector2(w / 2, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), UITheme.GOLD)


func _draw_npc() -> void:
	var bob := sin(Time.get_ticks_msec() / 70.0) * 0.6 if moving else 0.0
	match sub:
		"ebike", "bike", "moto":
			shadow(0.9, 0.35)
			var frame := Color(0.15, 0.15, 0.16) if sub != "moto" else color
			box(-0.8, 0.8, -0.12, 0.12, 0.25, 0.55, frame)
			for ws in [-0.6, 0.6]:
				draw_circle(_p(ws, -0.14, 0.3) + Vector2(0, bob), 6, Color(0.05, 0.05, 0.05))
			if sub == "ebike" and data.get("bag", false):
				box(-0.9, -0.3, -0.3, 0.3, 0.55, 1.0, Color(0.75, 0.72, 0.65))
			# rider
			box(-0.25, 0.15, -0.18, 0.18, 0.55, 1.35, Color(0.12, 0.12, 0.14))
			draw_circle(_p(0.0, 0.0, 1.55) + Vector2(0, bob), 6, Color(0.85, 0.7, 0.58))
		"tractor":
			shadow(1.6, 0.9)
			box(-1.4, 1.0, -0.6, 0.6, 0.4, 1.0, Color(0.2, 0.45, 0.25))
			box(-1.4, -0.4, -0.55, 0.55, 1.0, 1.9, Color(0.25, 0.3, 0.3))
			draw_circle(_p(-1.0, -0.65, 0.6), 11, Color(0.06, 0.06, 0.06))
			draw_circle(_p(0.8, -0.65, 0.35), 7, Color(0.06, 0.06, 0.06))
		"bigtruck":
			shadow(4.0, 1.4)
			box(-4.2, 1.6, -1.2, 1.2, 0.5, 3.3, Color(0.75, 0.72, 0.66))
			box(1.7, 3.6, -1.15, 1.15, 0.5, 2.8, color)
			box(2.6, 3.55, -1.17, -1.14, 1.8, 2.6, Color(0.2, 0.3, 0.4))
			for ws in [-3.2, -1.8, 2.8]:
				draw_circle(_p(ws, -1.22, 0.5), 9, Color(0.05, 0.05, 0.05))
		_:
			shadow(2.0, 1.0)
			var big := sub in ["suv", "van_silver"]
			var c := Color(0.72, 0.74, 0.76) if sub == "van_silver" else color
			box(-1.9, 1.9, -0.85, 0.85, 0.3, 1.0 if not big else 1.2, c)
			box(-1.2 if not big else -1.8, 0.8, -0.75, 0.75, 1.0 if not big else 1.2, 1.5 if not big else 2.0, c.lightened(0.12))
			box(-0.95, 0.75, -0.77, -0.74, 1.05, 1.45, Color(0.2, 0.3, 0.4))
			for ws in [-1.2, 1.2]:
				draw_circle(_p(ws, -0.87, 0.3) + Vector2(0, bob * 0.3), 6, Color(0.05, 0.05, 0.05))


## Things blocking the road (until the baked obs_* art exists).
func _draw_obs() -> void:
	match sub:
		"rubble":
			shadow(1.2, 1.0)
			var rng := RandomNumberGenerator.new()
			rng.seed = int(absf(s) * 10.0)
			for i in 9:
				var a := rng.randf_range(-0.8, 0.8)
				var b := rng.randf_range(-0.7, 0.7)
				var hh := rng.randf_range(0.15, 0.5) * (1.0 - absf(a))
				var c := Color(0.4, 0.37, 0.33).darkened(rng.randf_range(0.0, 0.35))
				box(a - 0.25, a + 0.25, b - 0.2, b + 0.2, 0.0, hh + 0.1, c)
		"tree":
			shadow(0.6, 1.8, 0.3)
			box(-0.22, 0.22, -1.7, 1.7, 0.0, 0.42, Color(0.3, 0.22, 0.15))
			box(-0.35, 0.35, 1.5, 1.9, 0.0, 0.7, Color(0.26, 0.19, 0.13))
			for bl in [-1.0, -0.2, 0.7]:
				box(-0.06, 0.6, bl, bl + 0.08, 0.35, 0.45, Color(0.33, 0.25, 0.17))
				box(0.45, 0.55, bl, bl + 0.08, 0.4, 1.1, Color(0.33, 0.25, 0.17))
		"barrier":
			shadow(0.5, 1.3)
			box(-0.3, 0.3, -1.1, 1.1, 0.0, 0.8, Color(0.62, 0.6, 0.56))
			for i in 4:
				var bl := -1.0 + i * 0.55
				box(-0.32, -0.29, bl, bl + 0.27, 0.45, 0.7, Color(0.85, 0.15, 0.12))
		"cones":
			for i in 5:
				var cl := -0.9 + i * 0.45
				if i == 1 or i == 3:
					box(-0.35, 0.15, cl - 0.12, cl + 0.12, 0.0, 0.22, Color(0.95, 0.45, 0.1))
				else:
					box(-0.15, 0.15, cl - 0.15, cl + 0.15, 0.0, 0.06, Color(0.2, 0.2, 0.2))
					box(-0.1, 0.1, cl - 0.1, cl + 0.1, 0.06, 0.6, Color(0.95, 0.45, 0.1))
					box(-0.11, 0.11, cl - 0.11, cl + 0.11, 0.3, 0.4, Color(0.95, 0.95, 0.9))
		"crates":
			shadow(1.0, 0.9)
			box(-0.6, 0.0, -0.5, 0.1, 0.0, 0.55, Color(0.55, 0.38, 0.2))
			box(0.1, 0.6, -0.2, 0.4, 0.0, 0.45, Color(0.62, 0.5, 0.32))
			box(-0.4, 0.1, -0.35, 0.15, 0.55, 0.95, Color(0.5, 0.34, 0.18))
			box(0.0, 0.5, 0.45, 0.85, 0.0, 0.3, Color(0.7, 0.62, 0.45))
		"car":
			shadow(2.0, 1.1)
			var rust := Color(0.42, 0.25, 0.16)
			box(-1.0, 1.0, -1.9, 1.9, 0.25, 0.95, rust)
			box(-0.8, 0.8, -1.0, 0.8, 0.95, 1.4, rust.lightened(0.1))
			box(-0.82, -0.79, -0.9, 0.7, 1.0, 1.35, Color(0.12, 0.14, 0.16))
			for wl in [-1.2, 1.2]:
				draw_circle(_p(-1.02, wl, 0.3), 6, Color(0.05, 0.05, 0.05))
		"bus":
			shadow(2.5, 3.0)
			box(-1.3, 1.3, -2.8, 2.8, 0.0, 2.4, Color(0.75, 0.68, 0.3))
			box(-1.32, 1.32, -2.8, 2.8, 1.0, 1.6, Color(0.2, 0.25, 0.3))
			for wl in [-1.8, 1.6]:
				draw_circle(_p(1.32, wl, 2.4), 9, Color(0.05, 0.05, 0.05))
		"pothole":
			var pts := PackedVector2Array()
			for i in 14:
				var a := TAU * i / 14.0
				pts.append(_p(cos(a) * 0.9 * (0.85 + 0.15 * sin(a * 3.0)), sin(a) * 0.75, 0))
			draw_colored_polygon(pts, Color(0.03, 0.03, 0.03, 0.9))
		"oil":
			var pts2 := PackedVector2Array()
			for i in 16:
				var a := TAU * i / 16.0
				pts2.append(_p(cos(a) * 1.1 * (0.8 + 0.2 * sin(a * 2.0 + 1.0)), sin(a) * 0.8, 0))
			draw_colored_polygon(pts2, Color(0.05, 0.04, 0.08, 0.75))
			draw_colored_polygon(pts2, Color(0.4, 0.2, 0.6, 0.12))


func _draw_bubble() -> void:
	if bubble == "":
		return
	var f := UITheme.font()
	var txt := bubble if bubble.length() <= 18 else bubble.substr(0, 17) + "…"
	var sz := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12))
	var top := _p(0, 0, 2.6 if kind == "npc" else 2.2)
	var r := Rect2(top - Vector2(sz.x / 2 + 6, sz.y + 10), Vector2(sz.x + 12, sz.y + 8))
	draw_rect(r, Color(1, 1, 0.96, 0.92))
	draw_rect(r, Color(0.2, 0.2, 0.2), false, 1.0)
	draw_colored_polygon(PackedVector2Array([top + Vector2(-4, -3), top + Vector2(4, -3), top + Vector2(0, 3)]), Color(1, 1, 0.96, 0.92))
	draw_string(f, r.position + Vector2(6, sz.y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), Color(0.1, 0.1, 0.1))


func _draw_overlays() -> void:
	var f := UITheme.font()
	match kind:
		"light":
			var red := light_state == "red"
			var t := str(ceili(light_t))
			draw_string_outline(f, _p(0, 0, 4.4), t, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), 4, Color.BLACK)
			draw_string(f, _p(0, 0, 4.4), t, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), Color(1, 0.3, 0.2) if red else Color(0.4, 1, 0.5))
			draw_line(_p(-0.3, 1.0, 0), _p(-0.3, 8.0, 0), Color(0.9, 0.9, 0.85, 0.8), 3.0)
		"sign":
			var w := f.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12)).x
			var p := _p(0, 0, 3.4) - Vector2(w / 2, 0)
			draw_string_outline(f, p, sub, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), 4, Color.BLACK)
			draw_string(f, p, sub, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), Color(0.95, 0.95, 0.9))
	if kind == "station":
		var f3 := UITheme.font()
		var w := f3.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16)).x
		var pn := _p(0, -3.0, 6.5) - Vector2(w / 2, 0)
		draw_string_outline(f3, pn, label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), 5, Color.BLACK)
		draw_string(f3, pn, label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(16), UITheme.GOLD)
	_draw_label()
	_draw_bubble()


func _draw_label() -> void:
	if label != "" and kind in ["box", "car", "wreck", "monster", "npc"]:
		var f4 := UITheme.font()
		var w4 := f4.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12)).x
		var pl := _p(0, 0, 1.0 if kind == "box" else 2.0) - Vector2(w4 / 2, 0)
		var lc := Color(0.6, 0.85, 1.0) if kind == "npc" else (Color(1.0, 0.55, 0.45) if kind == "monster" else Color(0.95, 0.9, 0.75))
		draw_string_outline(f4, pl, label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), 3, Color.BLACK)
		draw_string(f4, pl, label, HORIZONTAL_ALIGNMENT_LEFT, -1, UITheme.wfs(12), lc)
