class_name CombatFigure
extends Node2D
## The look of one Combatant. Uses the baked IsoActor sprite set when it
## exists (assets/sprites/<id>.res or mon_<id>.res); otherwise draws a bold
## procedural stand-in so nothing is ever invisible.

const HERO_WEAPON_LAYERS := ["machete", "saw", "staff", "dagger"]
const OUTFITS := ["sport", "coat_rose", "green_set"]

var unit: Combatant
var actor: IsoActor
var shape := "humanoid"
var color := Color(0.4, 0.6, 0.3)
var anim := &"idle"
var anim_t := 0.0
var tint := Color(1, 1, 1)      # red during wind-ups
var _t := 0.0


func setup(u: Combatant) -> CombatFigure:
	unit = u
	u.figure = self
	if u.hero:
		shape = "hero"
		_make_hero_actor()
	else:
		shape = String(u.prof.get("shape", "humanoid"))
		color = Color.from_string(String(u.def.get("color", "#5a7a3a")), Color(0.35, 0.5, 0.25))
		_make_monster_actor()
	return self


func _make_hero_actor() -> void:
	var ss := RM.sprite_set("heroine")
	if ss == null:
		return
	actor = IsoActor.new()
	actor.sprite_set = ss
	refresh_hero_layers()
	actor.play(&"idle")
	add_child(actor)


## Outfit + equipped weapon visible, hair hidden under the green set.
func refresh_hero_layers() -> void:
	if actor == null:
		return
	var wl: String = (CombatRules.WEAPONS.get(GS.weapon, {}) as Dictionary).get("layer", "")
	var hide := PackedStringArray()
	for layer in actor.sprite_set.layers:
		var ln := String(layer)
		if ln.begins_with("_"):
			continue
		if ln == "hair":
			if GS.outfit == "green_set":
				hide.append(ln)
			continue
		if ln in OUTFITS:
			if ln != GS.outfit:
				hide.append(ln)
			continue
		if ln in HERO_WEAPON_LAYERS:
			if ln != wl:
				hide.append(ln)
			continue
	actor.hidden_layers = hide


func _make_monster_actor() -> void:
	var ss := RM.sprite_set(unit.id)
	if ss == null:
		ss = RM.sprite_set("mon_" + unit.id)
	if ss == null:
		return
	actor = IsoActor.new()
	actor.sprite_set = ss
	if ss.has_layer(unit.id) and ss.layers.size() > 1:
		var hide := PackedStringArray()
		for layer in ss.layers:
			if String(layer) != unit.id and not String(layer).begins_with("_"):
				hide.append(String(layer))
		actor.hidden_layers = hide
	actor.play(&"idle")
	add_child(actor)


## Plays an action (falls back to idle when the sprite set lacks it).
func play(a: StringName, restart := false) -> void:
	if a != anim or restart:
		anim_t = 0.0
	anim = a
	if actor:
		var use := a
		if not actor.sprite_set.has_action(use):
			use = &"walk" if a == &"run" and actor.sprite_set.has_action(&"walk") else &"idle"
		actor.play(use, restart)


func face(road_dir: Vector2) -> void:
	if actor and road_dir.length() > 0.01:
		actor.face(RM.dir_to_screen(road_dir))


func set_paused(p: bool) -> void:
	if actor and not unit.dead:
		actor.playing = not p


## Pixel height of the figure above its feet (HP bars, labels).
func top() -> float:
	if unit.hero:
		return 92.0
	return 26.0 + unit.size * 80.0


func tick(dt: float) -> void:
	_t += dt
	anim_t += dt
	var m := tint
	if unit.flash > 0.0:
		m = Color(3.0, 3.0, 3.0)
	if unit.dead:
		m = Color(0.45, 0.4, 0.4, modulate.a) if not unit.fogged else m
	if actor:
		actor.modulate = Color(m.r, m.g, m.b, 1.0)
	queue_redraw()


# ---------------------------------------------------------------------------
# procedural stand-ins
# ---------------------------------------------------------------------------

func _draw() -> void:
	var k := unit.size / 0.5
	# a solid ground shadow even under baked sprites keeps units readable
	if actor == null or unit.dead:
		_shadow(maxf(unit.size, 0.3) * (1.4 if unit.hero else 1.0))
	if actor:
		return
	var sd := RM.dir_to_screen(unit.facing)
	var fx := 1.0 if sd.x >= 0.0 else -1.0
	var lunge := Vector2.ZERO
	if anim in [&"attack", &"kick"]:
		lunge = sd.normalized() * 6.0 * sin(clampf(anim_t / 0.3, 0.0, 1.0) * PI)
	if anim == &"hurt":
		lunge = Vector2(sin(_t * 60.0) * 2.0, 0)
	var bob := sin(_t * 9.0) * 1.5 if anim in [&"walk", &"run"] else 0.0
	var base := lunge + Vector2(0, -bob)
	var c := color
	if unit.flash > 0.0:
		c = Color(1, 1, 1)
	elif tint != Color(1, 1, 1):
		c = c.lerp(Color(1, 0.2, 0.15), 0.55)
	if unit.dead:
		draw_set_transform(Vector2(0, 0), 0.0, Vector2(1.25, 0.45))
		c = c.darkened(0.55)
	match shape:
		"hero": _draw_hero(base, fx)
		"rat": _draw_rat(base, k, fx, c)
		"ball": _draw_ball(base, k, c)
		"eye": _draw_eye(base, k, sd, c)
		"head": _draw_head(base, k, fx, c)
		"boar": _draw_boar(base, k, fx, c)
		"dog": _draw_dog(base, k, fx, c)
		"blob": _draw_blob(base, k, c)
		_: _draw_humanoid(base, k, fx, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _shadow(r: float) -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var t := TAU * i / 16.0
		pts.append(RM.to_screen(cos(t) * r, sin(t) * r * 0.8))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.4))


func _ell(c: Vector2, rx: float, ry: float, col: Color, outline := true) -> void:
	var pts := PackedVector2Array()
	for i in 20:
		var t := TAU * i / 20.0
		pts.append(c + Vector2(cos(t) * rx, sin(t) * ry))
	if outline:
		var o := PackedVector2Array()
		for i in 20:
			var t := TAU * i / 20.0
			o.append(c + Vector2(cos(t) * (rx + 1.5), sin(t) * (ry + 1.5)))
		draw_colored_polygon(o, Color(0.03, 0.02, 0.02))
	draw_colored_polygon(pts, col)


func _circ(c: Vector2, r: float, col: Color) -> void:
	draw_circle(c, r + 1.5, Color(0.03, 0.02, 0.02))
	draw_circle(c, r, col)


func _eyes(c: Vector2, gap: float, r: float, col := Color(1, 0.15, 0.1)) -> void:
	draw_circle(c + Vector2(-gap, 0), r, col)
	draw_circle(c + Vector2(gap, 0), r, col)


func _draw_hero(b: Vector2, fx: float) -> void:
	var body := {"sport": Color(0.95, 0.55, 0.7), "coat_rose": Color(0.8, 0.25, 0.4), "green_set": Color(0.35, 0.7, 0.35)}.get(GS.outfit, Color(0.95, 0.55, 0.7)) as Color
	if unit.flash > 0.0:
		body = Color(1, 1, 1)
	var walk := sin(_t * 12.0) * 3.0 if anim in [&"walk", &"run"] else 0.0
	if unit.dead:
		draw_set_transform(Vector2(0, -4), PI / 2 * fx, Vector2.ONE)
	draw_rect(Rect2(b + Vector2(-6, -30 + walk * 0.2), Vector2(5, 30)), Color(0.03, 0.02, 0.02))
	draw_rect(Rect2(b + Vector2(1, -30 - walk * 0.2), Vector2(5, 30)), Color(0.03, 0.02, 0.02))
	draw_rect(Rect2(b + Vector2(-5, -29), Vector2(3, 28 + walk * 0.3)), Color(0.2, 0.2, 0.32))
	draw_rect(Rect2(b + Vector2(2, -29), Vector2(3, 28 - walk * 0.3)), Color(0.2, 0.2, 0.32))
	if anim == &"kick":
		draw_line(b + Vector2(2, -22), b + Vector2(16 * fx, -26), Color(0.2, 0.2, 0.32), 4.0)
	draw_rect(Rect2(b + Vector2(-8, -66), Vector2(16, 38)), Color(0.03, 0.02, 0.02))
	draw_rect(Rect2(b + Vector2(-7, -65), Vector2(14, 36)), body)
	_circ(b + Vector2(0, -74), 8.0, Color(0.96, 0.82, 0.7))
	if GS.outfit != "green_set":
		draw_rect(Rect2(b + Vector2(-9, -84), Vector2(18, 7)), Color(0.12, 0.08, 0.07))
		draw_line(b + Vector2(-7 * fx, -78), b + Vector2(-12 * fx, -60), Color(0.12, 0.08, 0.07), 4.0)
	else:
		draw_rect(Rect2(b + Vector2(-9, -84), Vector2(18, 6)), Color(0.25, 0.55, 0.25))
	draw_circle(b + Vector2(3 * fx, -75), 1.5, Color(0.1, 0.05, 0.05))
	if GS.weapon != "":
		var sd := RM.dir_to_screen(unit.facing).normalized()
		var reach := 22.0 if GS.weapon in ["monkey_staff"] else 16.0
		var swing := 0.0
		if anim == &"attack":
			swing = sin(clampf(anim_t / 0.3, 0.0, 1.0) * PI) * 1.2
		var dir := sd.rotated(-swing * fx)
		var hand := b + Vector2(6 * fx, -46)
		var wc := Color(1, 0.45, 0.7) if GS.weapon == "pink_chainsaw" else Color(0.85, 0.85, 0.9)
		if GS.weapon == "poison_dagger":
			wc = Color(0.4, 1.0, 0.4)
		draw_line(hand, hand + dir * reach, Color(0.03, 0.02, 0.02), 5.0)
		draw_line(hand, hand + dir * reach, wc, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_rat(b: Vector2, k: float, fx: float, c: Color) -> void:
	draw_line(b + Vector2(-12 * k * fx, -5 * k), b + Vector2(-24 * k * fx, -2 * k), Color(0.85, 0.6, 0.6), 2.0)
	_ell(b + Vector2(0, -9 * k), 15 * k, 9 * k, c)
	_circ(b + Vector2(13 * k * fx, -11 * k), 7 * k, c.lightened(0.1))
	_circ(b + Vector2(9 * k * fx, -19 * k), 4 * k, c.lightened(0.25))
	draw_circle(b + Vector2(16 * k * fx, -13 * k), 2.0, Color(1, 0.15, 0.1))
	draw_line(b + Vector2(19 * k * fx, -10 * k), b + Vector2(21 * k * fx, -8 * k), Color(1, 1, 1), 2.0)


func _draw_ball(b: Vector2, k: float, c: Color) -> void:
	var ctr := b + Vector2(0, -15 * k)
	var rot := _t * (6.0 if anim in [&"walk", &"run", &"attack"] else 1.0)
	for i in 12:
		var a := rot + TAU * i / 12.0
		var d := Vector2(cos(a), sin(a))
		draw_line(ctr + d * 11 * k, ctr + d * 21 * k, Color(0.03, 0.02, 0.02), 4.0)
		draw_line(ctr + d * 11 * k, ctr + d * 20 * k, c.lightened(0.35), 2.0)
	_circ(ctr, 14 * k, c)
	_eyes(ctr + Vector2(0, -2 * k), 5 * k, 2.5)


func _draw_eye(b: Vector2, k: float, sd: Vector2, c: Color) -> void:
	var ctr := b + Vector2(0, -30 * k + sin(_t * 3.0) * 3.0)
	_ell(ctr, 19 * k, 16 * k, c)
	for i in 4:
		var x := (-12 + i * 8) * k
		draw_line(ctr + Vector2(x, 12 * k), b + Vector2(x * 1.2, -2), c.darkened(0.3), 3.0)
	_circ(ctr + Vector2(0, -2 * k), 10 * k, Color(0.97, 0.95, 0.9))
	var look := sd.normalized() * 4 * k
	draw_circle(ctr + Vector2(0, -2 * k) + look, 5 * k, Color(0.8, 0.1, 0.15) if tint != Color(1, 1, 1) else Color(0.1, 0.05, 0.1))


func _draw_head(b: Vector2, k: float, fx: float, c: Color) -> void:
	draw_rect(Rect2(b + Vector2(-5 * k, -16 * k), Vector2(10 * k, 16 * k)), c.darkened(0.35))
	_circ(b + Vector2(0, -34 * k), 21 * k, c)
	draw_circle(b + Vector2(-7 * k + 3 * fx, -38 * k), 4 * k, Color(0.05, 0.05, 0.05))
	draw_circle(b + Vector2(7 * k + 3 * fx, -38 * k), 4 * k, Color(0.05, 0.05, 0.05))
	draw_circle(b + Vector2(-6 * k + 3 * fx, -39 * k), 1.5, Color(1, 0.2, 0.1))
	draw_circle(b + Vector2(8 * k + 3 * fx, -39 * k), 1.5, Color(1, 0.2, 0.1))
	draw_line(b + Vector2(-8 * k, -25 * k), b + Vector2(8 * k, -25 * k), Color(0.3, 0.05, 0.05), 3.0)


func _draw_boar(b: Vector2, k: float, fx: float, c: Color) -> void:
	for lx in [-12, -4, 6, 13]:
		draw_rect(Rect2(b + Vector2(lx * k, -8 * k), Vector2(4 * k, 8 * k)), c.darkened(0.4))
	_ell(b + Vector2(0, -17 * k), 22 * k, 12 * k, c)
	for i in 5:
		var x := (-10 + i * 5) * k
		draw_line(b + Vector2(x, -28 * k), b + Vector2(x - 2, -33 * k), c.darkened(0.5), 2.0)
	var h := b + Vector2(22 * k * fx, -17 * k)
	_circ(h, 9 * k, c.darkened(0.1))
	draw_line(h + Vector2(4 * k * fx, 3 * k), h + Vector2(11 * k * fx, -4 * k), Color(0.95, 0.92, 0.8), 3.0)
	draw_circle(h + Vector2(2 * k * fx, -4 * k), 2.0, Color(1, 0.2, 0.1))


func _draw_dog(b: Vector2, k: float, fx: float, c: Color) -> void:
	for lx in [-12, -6, 6, 12]:
		draw_line(b + Vector2(lx * k, -12 * k), b + Vector2(lx * k + sin(_t * 12.0 + lx) * 2.0, 0), Color(0.03, 0.02, 0.02), 4.0)
	_ell(b + Vector2(0, -18 * k), 18 * k, 8 * k, c.lightened(0.12))
	draw_line(b + Vector2(-17 * k * fx, -20 * k), b + Vector2(-27 * k * fx, -28 * k), c.lightened(0.12), 3.0)
	var h := b + Vector2(19 * k * fx, -27 * k)
	_circ(h, 8 * k, c.lightened(0.15))
	draw_colored_polygon(PackedVector2Array([h + Vector2(-4 * k, -6 * k), h + Vector2(0, -15 * k), h + Vector2(3 * k, -6 * k)]), c.lightened(0.15))
	draw_circle(h + Vector2(3 * k * fx, -2 * k), 2.0, Color(1, 0.2, 0.1))
	draw_line(h + Vector2(4 * k * fx, 4 * k), h + Vector2(6 * k * fx, 8 * k), Color(1, 1, 1), 2.0)


func _draw_humanoid(b: Vector2, k: float, fx: float, c: Color) -> void:
	var walk := sin(_t * 12.0) * 3.0 if anim in [&"walk", &"run"] else 0.0
	draw_line(b + Vector2(-4 * k, -22 * k), b + Vector2(-5 * k - walk, 0), Color(0.03, 0.02, 0.02), 5.0)
	draw_line(b + Vector2(4 * k, -22 * k), b + Vector2(5 * k + walk, 0), Color(0.03, 0.02, 0.02), 5.0)
	_ell(b + Vector2(0, -36 * k), 11 * k, 16 * k, c.darkened(0.25))
	draw_line(b + Vector2(9 * k * fx, -44 * k), b + Vector2(18 * k * fx, -34 * k + walk), c.darkened(0.25), 4.0)
	_circ(b + Vector2(0, -58 * k), 9 * k, Color(0.75, 0.8, 0.65))
	for i in 7:
		var a := -PI + PI * i / 6.0
		draw_line(b + Vector2(0, -60 * k), b + Vector2(0, -60 * k) + Vector2(cos(a), sin(a) * 1.2) * 16 * k, c, 3.0)
	_eyes(b + Vector2(3 * fx, -58 * k), 3.5 * k, 1.8)


func _draw_blob(b: Vector2, k: float, c: Color) -> void:
	_ell(b + Vector2(0, -22 * k), 20 * k, 22 * k, Color(c.r, c.g, c.b, 0.85), false)
	_eyes(b + Vector2(0, -30 * k), 6 * k, 2.5, Color(0.8, 0.85, 1.0))
