class_name CombatRules
extends RefCounted
## Numbers for the real-time-with-pause fight. See design/combat.md §3–6.

const FRICTION := 8.0           # m/s² ground friction for knock-back
const HERO_MAX_L := 5.2         # the heroine never walks into the fog herself
const MAX_ATTACKERS := 3        # monsters allowed to swing at once
const HERO_WINDUP := 0.22       # attack frame 3 at 12 fps

## Per-weapon timing and special effects; atk/range come from weapons.json.
const WEAPONS := {
	"": {"atk": 3.0, "interval": 1.0, "range": 0.9, "layer": ""},
	"machete": {"interval": 1.0, "cleave": 0.6, "layer": "machete"},
	"dagger": {"interval": 0.72, "crit": 0.15, "layer": "dagger"},
	"poison_dagger": {"interval": 0.72, "crit": 0.10, "poison": 2.0, "layer": "dagger"},
	"monkey_staff": {"interval": 1.1, "crit": 0.10, "knock": 4.0, "stun_chance": 0.15, "layer": "staff"},
	"pink_chainsaw": {"interval": 1.67, "saw_ticks": 4, "saw_each": 0.3, "layer": "saw"},
}

## Monster behaviour templates; monsters.json may add "ai": {...} to override.
const PROFILES := {
	"rat": {"ai": "swarm", "eva": 25.0, "mass": 0.4, "reach": 0.7, "cd": 0.9, "windup": 0.25, "flee_hp": 0.35, "shape": "rat"},
	"bald_rat": {"ai": "flank", "eva": 15.0, "mass": 0.6, "reach": 0.75, "cd": 1.0, "windup": 0.3, "shape": "rat"},
	"thorn_ball": {"ai": "roller", "eva": 5.0, "mass": 0.8, "reach": 0.7, "cd": 1.4, "windup": 0.45, "thorns": 1.0, "charge_speed": 7.0, "charge_len": 5.0, "shape": "ball"},
	"big_eye": {"ai": "ranged", "eva": 5.0, "mass": 1.0, "reach": 0.8, "cd": 2.2, "windup": 0.5, "range": 4.5, "proj_speed": 5.5, "shape": "eye"},
	"white_head": {"ai": "brute", "eva": 0.0, "mass": 1.3, "reach": 1.1, "cd": 2.0, "windup": 0.7, "slam_r": 1.4, "shape": "head"},
	"boar": {"ai": "charger", "eva": 5.0, "mass": 2.2, "reach": 1.0, "cd": 1.6, "windup": 0.4, "charge_speed": 9.0, "charge_len": 7.0, "shape": "boar"},
	"wolfdog": {"ai": "flank", "eva": 25.0, "mass": 1.0, "reach": 0.9, "cd": 1.1, "windup": 0.25, "lunge": 1.5, "shape": "dog"},
	"green_hair": {"ai": "brawler", "eva": 10.0, "mass": 0.9, "reach": 0.85, "cd": 1.3, "windup": 0.35, "shape": "humanoid"},
	"shadow": {"ai": "passive", "eva": 0.0, "mass": 3.0, "reach": 0.5, "cd": 9.0, "windup": 1.0, "shape": "blob"},
}


static func profile(id: String, def: Dictionary) -> Dictionary:
	var p: Dictionary
	if PROFILES.has(id):
		p = (PROFILES[id] as Dictionary).duplicate()
	else:
		var spd: float = float(def.get("speed", 2.0))
		var sz: float = float(def.get("size", 0.5))
		var ai := "brawler"
		if spd > 3.0:
			ai = "flank"
		elif sz > 0.7:
			ai = "charger"
		p = {"ai": ai, "eva": 10.0, "mass": maxf(sz * 1.8, 0.4), "reach": 0.6 + sz * 0.5, "cd": 1.3,
				"windup": 0.4, "charge_speed": 8.0, "charge_len": 6.0, "shape": "humanoid" if sz >= 0.45 else "rat"}
	var over: Variant = def.get("ai", null)
	if over is Dictionary:
		p.merge(over as Dictionary, true)
	return p


# ---------------------------------------------------------------------------
# heroine
# ---------------------------------------------------------------------------

## Stat with the "vs" title bonus (绿毛克星 / 刽子手) when facing such enemies.
static func hero_stat(s: String, vs: Dictionary = {}) -> float:
	var v := GS.stat(s)
	if GS.title != "" and DB.titles.has(GS.title):
		var t: Dictionary = DB.titles[GS.title]
		var against: String = t.get("vs", "")
		if against != "" and bool(vs.get(against, false)):
			var b: Dictionary = t.get("bonus", {})
			v += float(b.get(s, 0))
	return v


static func weapon() -> Dictionary:
	var id := GS.weapon
	var base: Dictionary = (WEAPONS.get(id, WEAPONS[""]) as Dictionary).duplicate()
	var w: Dictionary = DB.weapons.get(id, {})
	base["id"] = id
	base["atk"] = float(w.get("atk", base.get("atk", 3.0)))
	base["range"] = float(w.get("range", base.get("range", 1.0)))
	base["name"] = String(w.get("name", "空手"))
	base["lv"] = int(GS.weapon_lv.get(id, 0))
	return base


static func hero_damage(w: Dictionary, vs: Dictionary, rng: RandomNumberGenerator) -> float:
	var atk: float = w["atk"]
	var lv: int = w["lv"]
	return atk * rng.randf_range(0.8, 1.2) * (1.0 + hero_stat("str", vs) / 100.0) * (1.0 + 0.15 * lv)


static func attack_interval(w: Dictionary, vs: Dictionary = {}) -> float:
	var iv: float = w.get("interval", 1.0)
	iv /= maxf(1.0 + (hero_stat("agi", vs) - 25.0) / 100.0, 0.4)
	if String(w.get("id", "")) == "pink_chainsaw" and hero_stat("str", vs) < 30.0:
		iv /= 0.7
	return iv


static func hit_chance(eva: float, vs: Dictionary = {}) -> float:
	return clampf(0.85 + (hero_stat("agi", vs) - 25.0) / 100.0 - eva / 100.0, 0.4, 0.97)


static func crit_chance(w: Dictionary, vs: Dictionary = {}) -> float:
	return 0.05 + hero_stat("agi", vs) / 500.0 + float(w.get("crit", 0.0))


static func move_speed() -> float:
	return 3.0 * clampf(1.0 + (GS.stat("agi") - 25.0) / 150.0, 0.6, 1.8)


static func dodge_chance(vs: Dictionary = {}) -> float:
	return clampf(hero_stat("agi", vs) / 250.0, 0.05, 0.35)


static func damage_taken(atk: float, mult: float, rng: RandomNumberGenerator, vs: Dictionary = {}) -> float:
	return atk * rng.randf_range(0.8, 1.2) * clampf(1.0 - hero_stat("con", vs) / 200.0, 0.3, 1.0) * 0.5 * mult


static func kick_cooldown() -> float:
	return 2.5 * clampf(1.0 - (GS.stat("agi") - 25.0) / 200.0, 0.5, 1.2)


static func kick_damage(vs: Dictionary = {}) -> float:
	return 4.0 * (1.0 + hero_stat("str", vs) / 100.0) * 0.8


static func kick_impulse(mass: float, vs: Dictionary = {}) -> float:
	return (4.0 + hero_stat("str", vs) / 6.0) / maxf(mass, 0.3)


static func add_fatigue(amount: float) -> void:
	GS.stat_add("fatigue", amount * clampf(1.0 - GS.stat("con") / 200.0, 0.3, 1.0), true)


## Consumables usable from the hot bar: items whose "use" restores health.
static func hotbar_items() -> Array:
	var out: Array = []
	for id in GS.inv:
		var key := String(id)
		if int(GS.inv[id]) <= 0:
			continue
		var it := DB.item(key)
		var heal := 0.0
		for c in it.get("use", []):
			if c is Dictionary and (c as Dictionary).has("stat"):
				var st: Dictionary = (c as Dictionary)["stat"]
				heal += float(st.get("health", 0))
		if heal > 0.0:
			out.append({"id": key, "heal": heal, "name": DB.item_name(key)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["heal"]) > float(b["heal"]))
	return out.slice(0, 4)


## Apply an item's stat effects directly (no dialog during a fight).
static func use_item(id: String) -> bool:
	var it := DB.item(id)
	if not it.get("keep", false) and not GS.take(id, 1, true):
		return false
	for c in it.get("use", []):
		if c is Dictionary and (c as Dictionary).has("stat"):
			var st: Dictionary = (c as Dictionary)["stat"]
			for k in st:
				GS.stat_add(String(k), float(st[k]), true)
	Story.notify("item_used", {"item": id})
	return true
