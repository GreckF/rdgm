class_name IsoMath
extends RefCounted
## Helpers for the orthographic ground projection used by RetroIso, matching
## the camera of the Blender render script.
##
## Two common set-ups:
## - Isometric / dimetric (Diablo, Fallout): elevation 30 deg, grid turned
##   45 deg, 64x32 diamond tiles, [member ground_squash] = 0.5.
## - Oblique top-down (Legend-of-Mir-like 2D MMOs): elevation ~41.8 deg,
##   grid aligned with the screen, 48x32 rectangular tiles,
##   [member ground_squash] = 2/3.
## [RetroScreen.ground_squash] sets the value for the running game.
##
## Conventions shared by every part of RetroIso:
## - Ground tiles are diamonds TILE_W x TILE_H (64 x 32 by default).
## - Map +x runs down-right on screen, map +y runs down-left
##   (Godot TileSet layout DIAMOND_DOWN).
## - Sprite direction i of N faces the screen angle i * 360/N measured on the
##   *ground plane*, starting at screen-right and turning clockwise
##   (so with 8 directions: 0=E, 2=S/towards camera, 4=W, 6=N).

const TILE_W := 64
const TILE_H := 32
## Default vertical squash of the ground plane: sin(elevation). 0.5 for 2:1.
const GROUND_SQUASH := 0.5

## Current vertical squash of the ground plane, sin(camera elevation).
## Used by direction picking, ground distances and light ellipses.
static var ground_squash := GROUND_SQUASH


## sin(elevation): the squash for a camera elevation in degrees.
static func squash_for_elevation(degrees: float) -> float:
	return sin(deg_to_rad(degrees))


static func map_to_screen(cell: Vector2, tile_w: float = TILE_W, tile_h: float = TILE_H) -> Vector2:
	return Vector2((cell.x - cell.y) * tile_w * 0.5, (cell.x + cell.y) * tile_h * 0.5)


static func screen_to_map(p: Vector2, tile_w: float = TILE_W, tile_h: float = TILE_H) -> Vector2:
	var a := p.x / (tile_w * 0.5)
	var b := p.y / (tile_h * 0.5)
	return Vector2((a + b) * 0.5, (b - a) * 0.5)


## Undoes the 2:1 squash: a screen-space vector -> ground-plane vector.
static func screen_to_ground(v: Vector2) -> Vector2:
	return Vector2(v.x, v.y / ground_squash)


static func ground_to_screen(v: Vector2) -> Vector2:
	return Vector2(v.x, v.y * ground_squash)


## Sprite direction index (0..n-1) for a movement/facing vector in screen space.
static func direction_index(screen_vec: Vector2, n: int) -> int:
	if n <= 1 or screen_vec.length_squared() < 1e-8:
		return 0
	var g := screen_to_ground(screen_vec)
	var a := fposmod(atan2(g.y, g.x), TAU)
	return int(round(a / (TAU / n))) % n


## Unit screen-space vector for direction [param i] of [param n].
static func direction_vector(i: int, n: int) -> Vector2:
	var a := TAU * float(i) / float(maxi(n, 1))
	return ground_to_screen(Vector2(cos(a), sin(a)))


## Iso-aware distance: how far apart two screen points are on the ground.
static func ground_distance(a: Vector2, b: Vector2) -> float:
	return screen_to_ground(b - a).length()
