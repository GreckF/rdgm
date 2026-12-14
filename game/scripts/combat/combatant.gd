class_name Combatant
extends RefCounted
## One unit in the fight (the heroine or a monster), in road space.

var id := ""
var name := ""
var hero := false
var def := {}                   # monsters.json entry
var prof := {}                  # CombatRules profile
var vs := {}                    # {"green": true, "human": false} for title bonuses
var s := 0.0
var l := 0.0
var hp := 10.0
var max_hp := 10.0
var atk := 2.0
var spd := 2.0
var size := 0.45
var mass := 1.0
var facing := Vector2(1, 0)     # road-space direction
var push := Vector2.ZERO        # knock-back velocity (m/s)
var stun := 0.0                 # can't act
var invuln := 0.0
var flash := 0.0                # white hit flash
var dead := false
var fogged := false
var corpse_t := 0.0
var figure: CombatFigure
var index := 0                  # spawn index (swarm slot)

# action state machine (shared by hero and monsters)
var state := "idle"             # idle | move | windup | swing | charge | recover | roll | flee | use | saw
var state_t := 0.0
var cd := 0.0                   # attack cooldown
var target: Combatant
var aim := Vector2.ZERO         # locked direction / point for wind-ups and charges
var act := ""                   # what the wind-up leads to: melee | slam | charge | lunge | shoot
var hit_done := false
var travelled := 0.0
var token := false              # holds an attack token
var poison := []                # [[dps, t], ...]
var saw_left := 0
var saw_t := 0.0
var orbit := 1.0                # circling direction
var think_t := 0.0
var fled := 0.0


func pos() -> Vector2:
	return Vector2(s, l)


func dist(o: Combatant) -> float:
	return Vector2(o.s - s, o.l - l).length()


func dir_to(o: Combatant) -> Vector2:
	var d := Vector2(o.s - s, o.l - l)
	return d.normalized() if d.length() > 0.001 else facing


func set_state(st: String, t := 0.0) -> void:
	state = st
	state_t = t


func alive() -> bool:
	return not dead
