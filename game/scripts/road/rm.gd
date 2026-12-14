class_name RM
extends RefCounted
## Road-space maths. s = metres along the road (+X world, screen up-right),
## l = metres across (+Y world = driver's left, screen up-left), h = height.
## Matches the Blender camera (elevation 30°, azimuth -63.435°, 64 px/m).

const PPU := 64.0
const ALONG := Vector2(28.6217, -28.6217)
const ACROSS := Vector2(-57.2433, -14.3108)
const UP := 55.4256
const HALF := 6.4          # rendered road half width (beyond = black fog)
const FOG := 5.6           # past this lateral distance a unit falls into the fog
const LANES := [4.05, 1.75, -1.75, -4.05]   # L shoulder, L lane, R lane, R shoulder
const SEG := 8.0
const VIS := 0.16          # visual metres per second per km/h (time-lapse feel)

static var _inv := Transform2D(ALONG, ACROSS, Vector2.ZERO).affine_inverse()


static func to_screen(s: float, l: float, h := 0.0) -> Vector2:
	return ALONG * s + ACROSS * l + Vector2(0.0, -UP * h)


## Screen (relative to the road origin) back to (s, l) on the ground.
static func to_road(p: Vector2) -> Vector2:
	return _inv * p


## A ground-plane direction in road space to a screen direction.
static func dir_to_screen(d: Vector2) -> Vector2:
	return ALONG * d.x + ACROSS * d.y


## Screen-space direction (e.g. joystick) to road-space direction.
static func screen_dir_to_road(v: Vector2) -> Vector2:
	var r := _inv.basis_xform(v)
	return r.normalized() if r.length() > 0.001 else Vector2.ZERO


static func sprite_set(name: String) -> IsoSpriteSet:
	var p := "res://assets/sprites/%s.res" % name
	if ResourceLoader.exists(p):
		return load(p) as IsoSpriteSet
	return null
