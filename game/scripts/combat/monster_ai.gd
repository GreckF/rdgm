class_name MonsterAI
extends RefCounted
## Monster behaviour. think() returns the wanted velocity (m/s, road space);
## the Battle applies it with separation, knock-back and screen bounds.
## Every attack has a telegraphed wind-up so the heroine can roll away.


static func think(b: Battle, u: Combatant, dt: float) -> Vector2:
	var me := b.me
	u.cd -= dt
	u.think_t -= dt
	if u.stun > 0.0:
		if u.state in ["windup", "charge"]:
			u.set_state("idle")
		b.release_token(u)
		return Vector2.ZERO
	var p := u.prof
	var ai: String = p.get("ai", "brawler")
	var d := u.dist(me)
	var to := u.dir_to(me)
	match u.state:
		"windup":
			u.state_t -= dt
			if u.act in ["melee", "slam", "shoot"]:
				u.facing = to if u.act != "slam" else u.facing
			if u.state_t <= 0.0:
				_release(b, u)
			return Vector2.ZERO
		"charge":
			return _charge(b, u, dt)
		"recover":
			u.state_t -= dt
			if u.state_t <= 0.0:
				u.set_state("idle")
			return Vector2.ZERO
		"flee":
			u.state_t -= dt
			if u.state_t <= 0.0:
				u.set_state("idle")
			u.facing = -to
			return -to * u.spd * 1.1 + Vector2(0, -signf(u.l) * 0.6)
	if me.dead or b.hero_hidden():
		return _wander(u)
	# low-health swarm animals run off for a while, then come back
	var flee_hp: float = p.get("flee_hp", 0.0)
	if flee_hp > 0.0 and u.fled == 0.0 and u.hp < u.max_hp * flee_hp:
		u.fled = 1.0
		b.release_token(u)
		b.float_text(u, "吱！", Color(0.9, 0.9, 0.8))
		u.set_state("flee", 2.0)
		return Vector2.ZERO
	var reach: float = p.get("reach", 0.8)
	match ai:
		"passive":
			return _wander(u)
		"ranged":
			return _ranged(b, u, d, to, reach)
		"charger", "roller":
			return _charger(b, u, d, to, reach, ai)
		"brute":
			if d <= reach + 0.3 and u.cd <= 0.0 and b.take_token(u):
				u.aim = u.pos() + to * 0.9
				_windup(u, "slam", float(p.get("windup", 0.7)))
				return Vector2.ZERO
			return _approach(b, u, me.pos() - to * reach * 0.8, d, reach)
		"flank":
			var lunge: float = p.get("lunge", 0.0)
			if lunge > 0.0 and d > 1.2 and d < 2.3 and u.cd <= 0.0 and b.take_token(u):
				u.aim = to
				_windup(u, "lunge", float(p.get("windup", 0.25)))
				return Vector2.ZERO
			if d <= reach + 0.1 and u.cd <= 0.0 and b.take_token(u):
				_windup(u, "melee", float(p.get("windup", 0.3)))
				return Vector2.ZERO
			# go round to her back first
			var back := me.pos() - me.facing * reach * 0.9
			if d < 2.6 and Vector2(u.s, u.l).distance_to(back) > 0.5 and u.think_t > -2.5:
				var side := Vector2(-to.y, to.x) * u.orbit
				u.facing = to
				return (side * 0.9 + (back - u.pos()).normalized() * 0.6).normalized() * u.spd
			return _approach(b, u, back, d, reach)
		_:
			# swarm / brawler: surround her from spread-out angles
			if d <= reach + 0.1 and u.cd <= 0.0 and b.take_token(u):
				_windup(u, "melee", float(p.get("windup", 0.35)))
				return Vector2.ZERO
			var ang := u.index * 2.4 + (0.0 if ai == "brawler" else b.time * 0.3)
			var slot := me.pos() + Vector2(cos(ang), sin(ang)) * reach * 0.85
			return _approach(b, u, slot, d, reach)


static func _windup(u: Combatant, act: String, t: float) -> void:
	u.act = act
	u.hit_done = false
	u.set_state("windup", t)
	u.figure.play(&"attack", true)
	if randf() < 0.45:
		Sfx.play("cry_" + u.id if Sfx.has("cry_" + u.id) else "monster_cry", 0.6, 0.15)


## Walk towards a point; without an attack token, hover at ~2 m and circle.
static func _approach(b: Battle, u: Combatant, goal: Vector2, d: float, reach: float) -> Vector2:
	var to := u.dir_to(b.me)
	u.facing = to
	if not u.token and b.tokens_full() and d < 2.4:
		var side := Vector2(-to.y, to.x) * u.orbit
		var keep := (d - 2.0) * 0.8
		return (side * 0.7 + to * keep).limit_length(1.0) * u.spd * 0.7
	var v := goal - u.pos()
	if v.length() < 0.08 or d <= reach * 0.9:
		return Vector2.ZERO
	return v.normalized() * u.spd * clampf(v.length() * 2.0, 0.3, 1.0)


static func _wander(u: Combatant) -> Vector2:
	if u.think_t <= 0.0:
		u.think_t = 1.5 + randf() * 2.0
		u.aim = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
	u.facing = u.aim
	return u.aim * u.spd * 0.3


static func _ranged(b: Battle, u: Combatant, d: float, to: Vector2, reach: float) -> Vector2:
	var p := u.prof
	var rng: float = p.get("range", 4.5)
	u.facing = to
	if d <= reach + 0.1 and u.cd <= 0.0 and b.take_token(u):
		_windup(u, "melee", 0.3)
		return Vector2.ZERO
	if d < 2.5:
		return -to * u.spd * 0.8 + Vector2(-to.y, to.x) * u.orbit * 0.5
	if d > rng:
		return to * u.spd
	if u.cd <= 0.0:
		u.aim = to
		_windup(u, "shoot", float(p.get("windup", 0.5)))
		return Vector2.ZERO
	return Vector2(-to.y, to.x) * u.orbit * u.spd * 0.4


static func _charger(b: Battle, u: Combatant, d: float, to: Vector2, reach: float, ai: String) -> Vector2:
	var p := u.prof
	var lo := 2.5 if ai == "charger" else 1.5
	var hi: float = float(p.get("charge_len", 7.0)) - 0.5
	u.facing = to
	if d > lo and d < hi and u.cd <= 0.0 and b.take_token(u):
		u.aim = to
		_windup(u, "charge", float(p.get("windup", 0.4)) * 2.0)
		u.figure.play(&"idle")
		return Vector2.ZERO
	if d <= reach + 0.1 and u.cd <= 0.0 and b.take_token(u):
		_windup(u, "melee", float(p.get("windup", 0.4)))
		return Vector2.ZERO
	if d < lo:
		# too close for a run-up: back off to get room
		return -to * u.spd * 0.6 + Vector2(-to.y, to.x) * u.orbit * 0.6
	return _approach(b, u, b.me.pos() - to * 3.5, d, 3.0)


## The wind-up is over: strike.
static func _release(b: Battle, u: Combatant) -> void:
	var p := u.prof
	var cd: float = p.get("cd", 1.3)
	match u.act:
		"melee":
			var reach: float = p.get("reach", 0.8)
			if u.dist(b.me) <= reach + 0.4:
				var weak := 0.5 if String(p.get("ai", "")) == "ranged" else 1.0
				b.monster_hit(u, weak, 1.5, 0.0)
			u.cd = cd
			u.set_state("recover", 0.25)
			b.release_token(u)
		"slam":
			var r: float = p.get("slam_r", 1.4)
			b.shake(5.0, 0.25)
			b.dust(u.aim, r)
			if Vector2(b.me.s, b.me.l).distance_to(u.aim) <= r:
				b.monster_hit(u, 1.6, 4.5, 0.4)
			u.cd = cd
			u.set_state("recover", 0.5)
			b.release_token(u)
		"shoot":
			b.spawn_projectile(u, u.aim, float(p.get("proj_speed", 5.5)))
			u.cd = cd
			u.set_state("recover", 0.4)
			b.release_token(u)
		"charge", "lunge":
			u.travelled = 0.0
			u.hit_done = false
			u.set_state("charge")
			u.figure.play(&"walk")


static func _charge(b: Battle, u: Combatant, dt: float) -> Vector2:
	var p := u.prof
	var lunge := u.act == "lunge"
	var spd: float = 8.0 if lunge else float(p.get("charge_speed", 9.0))
	var length: float = float(p.get("lunge", 1.5)) if lunge else float(p.get("charge_len", 7.0))
	u.travelled += spd * dt
	u.facing = u.aim
	var reach: float = p.get("reach", 0.8)
	if not u.hit_done and u.dist(b.me) <= reach + 0.25:
		u.hit_done = true
		var mult := 1.0 if lunge else (2.0 if String(p.get("ai", "")) == "charger" else 1.5)
		b.monster_hit(u, mult, 1.5 if lunge else 5.0, 0.0 if lunge else 0.35)
		if not lunge:
			b.shake(6.0, 0.3)
		_end_charge(b, u, lunge, true)
		return Vector2.ZERO
	if u.travelled >= length:
		_end_charge(b, u, lunge, false)
		return Vector2.ZERO
	return u.aim * spd


static func _end_charge(b: Battle, u: Combatant, lunge: bool, hit: bool) -> void:
	u.cd = float(u.prof.get("cd", 1.5))
	b.release_token(u)
	if lunge or hit:
		u.set_state("recover", 0.4)
	else:
		# missed: dazed for a moment and easy to hurt
		u.set_state("recover", 1.2)
		u.stun = 1.2
		b.float_text(u, "撞懵了", Color(0.9, 0.9, 0.6))
