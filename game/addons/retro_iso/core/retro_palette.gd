@tool
@icon("res://addons/retro_iso/icons/palette.svg")
class_name RetroPalette
extends Resource
## An indexed colour palette (max 256 entries) plus a baked 3D lookup table.
##
## The LUT maps any RGB colour to the index of its nearest palette entry. It
## is what lets [RetroScreen] force the whole frame into the palette on the
## GPU with one texture fetch per pixel, the way 8-bit-era games looked.
## Bake it once (editor dock, CLI or [method bake_lut]); it is stored inside
## the resource so nothing is computed at runtime.

const MAX_COLORS := 256

@export var colors: PackedColorArray = PackedColorArray():
	set(value):
		colors = value
		_palette_tex = null
		emit_changed()

## Named index ranges, name -> Vector2i(start, length), e.g. "fire" for
## palette cycling. Palette files can declare them with comment lines:
## [code]# range fire 240 16[/code]
@export var ranges: Dictionary = {}

## Edge length of the 3D lookup table. 32 is plenty for 256 colours; 64 is
## more accurate for palettes with many close dark shades (bakes 8x slower).
@export_enum("16:16", "32:32", "64:64") var lut_size: int = 32

## Baked LUT: lut_size^3 bytes, palette indices, R fastest then G then B.
@export_storage var lut_data: PackedByteArray = PackedByteArray()

var _lut_tex: ImageTexture3D
var _palette_tex: ImageTexture


func size() -> int:
	return colors.size()


## Vector2i(start, length) of a named range, or [param fallback].
func get_range(name: String, fallback := Vector2i(0, 0)) -> Vector2i:
	return ranges.get(name, fallback)


func has_lut() -> bool:
	return lut_data.size() == lut_size * lut_size * lut_size and lut_size > 0


# --------------------------------------------------------------------------
# Loading
# --------------------------------------------------------------------------

## Loads a palette from .gpl (GIMP), .pal (JASC), .hex (one RRGGBB per line,
## Lospec) or an image (.png etc: every distinct opaque pixel, in reading
## order). Returns null on failure.
static func load_from_file(path: String) -> RetroPalette:
	var ext := path.get_extension().to_lower()
	var cols := PackedColorArray()
	match ext:
		"gpl", "pal", "hex", "txt":
			var f := FileAccess.open(path, FileAccess.READ)
			if f == null:
				push_error("RetroPalette: cannot open %s" % path)
				return null
			var lines := f.get_as_text().split("\n")
			if ext == "hex" or ext == "txt":
				cols = _parse_hex(lines)
			else:
				cols = _parse_rgb_lines(lines)
		_:
			var img := Image.load_from_file(path)
			if img == null:
				push_error("RetroPalette: cannot load image %s" % path)
				return null
			cols = _colors_from_image(img)
	if cols.is_empty():
		push_error("RetroPalette: no colours found in %s" % path)
		return null
	if cols.size() > MAX_COLORS:
		push_warning("RetroPalette: %s has %d colours, truncating to 256" % [path, cols.size()])
		cols = cols.slice(0, MAX_COLORS)
	var pal := RetroPalette.new()
	pal.colors = cols
	pal.resource_name = path.get_file().get_basename()
	var f2 := FileAccess.open(path, FileAccess.READ) if ext in ["gpl", "pal", "hex", "txt"] else null
	if f2:
		for raw in f2.get_as_text().split("\n"):
			var t := raw.strip_edges().split(" ", false)
			if t.size() >= 5 and t[0] == "#" and t[1] == "range" and t[3].is_valid_int() and t[4].is_valid_int():
				pal.ranges[t[2]] = Vector2i(int(t[3]), int(t[4]))
	return pal


static func _parse_hex(lines: PackedStringArray) -> PackedColorArray:
	var out := PackedColorArray()
	for raw in lines:
		var l := raw.strip_edges().trim_prefix("#")
		if l.length() >= 6 and l.substr(0, 6).is_valid_hex_number():
			out.append(Color.html(l.substr(0, 6)))
	return out


static func _parse_rgb_lines(lines: PackedStringArray) -> PackedColorArray:
	# Works for GIMP .gpl and JASC .pal: take every line that starts with
	# three integers in 0..255. Header lines ("GIMP Palette", "JASC-PAL",
	# "0100", the count) are skipped because they don't have three ints.
	var out := PackedColorArray()
	for raw in lines:
		var l := raw.strip_edges()
		if l.is_empty() or l.begins_with("#"):
			continue
		var tokens := l.replace("\t", " ").split(" ", false)
		if tokens.size() < 3 or not (tokens[0].is_valid_int() and tokens[1].is_valid_int() and tokens[2].is_valid_int()):
			continue
		out.append(Color8(int(tokens[0]), int(tokens[1]), int(tokens[2])))
	return out


static func _colors_from_image(img: Image) -> PackedColorArray:
	img.convert(Image.FORMAT_RGBA8)
	var seen := {}
	var out := PackedColorArray()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var key := c.to_rgba32() | 0xff
			if not seen.has(key):
				seen[key] = true
				out.append(Color(c.r, c.g, c.b, 1.0))
	return out


## Writes the palette as a GIMP .gpl file.
func save_gpl(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_line("GIMP Palette")
	f.store_line("Name: %s" % (resource_name if resource_name else "retro_iso"))
	f.store_line("Columns: 16")
	for r in ranges:
		f.store_line("# range %s %d %d" % [r, ranges[r].x, ranges[r].y])
	for i in colors.size():
		var c := colors[i]
		f.store_line("%3d %3d %3d\tc%d" % [c.r8, c.g8, c.b8, i])
	return OK


# --------------------------------------------------------------------------
# Matching
# --------------------------------------------------------------------------

## Perceptually weighted ("redmean") distance in sRGB, 0..255 scale, squared.
static func color_distance_sq(r1: float, g1: float, b1: float, r2: float, g2: float, b2: float) -> float:
	var rm := (r1 + r2) * 0.5
	var dr := r1 - r2
	var dg := g1 - g2
	var db := b1 - b2
	return (2.0 + rm / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - rm) / 256.0) * db * db


## Index of the palette entry nearest to [param c] (CPU, exact).
func nearest_index(c: Color) -> int:
	var r := c.r * 255.0
	var g := c.g * 255.0
	var b := c.b * 255.0
	var best := 0
	var best_d := INF
	for i in colors.size():
		var p := colors[i]
		var d := color_distance_sq(r, g, b, p.r * 255.0, p.g * 255.0, p.b * 255.0)
		if d < best_d:
			best_d = d
			best = i
	return best


## Fast nearest index using the baked LUT (falls back to exact search).
func lookup_index(c: Color) -> int:
	if not has_lut():
		return nearest_index(c)
	var n := lut_size
	var ri := clampi(int(c.r * n), 0, n - 1)
	var gi := clampi(int(c.g * n), 0, n - 1)
	var bi := clampi(int(c.b * n), 0, n - 1)
	return lut_data[(bi * n + gi) * n + ri]


# --------------------------------------------------------------------------
# Baking
# --------------------------------------------------------------------------

## Builds [member lut_data]. 32^3 x 256 colours takes a few seconds in the
## editor; it only has to be done when the palette changes.
func bake_lut() -> void:
	var n := lut_size
	var count := colors.size()
	assert(count > 0 and count <= MAX_COLORS, "RetroPalette: palette must have 1..256 colours")
	var pr := PackedFloat32Array()
	var pg := PackedFloat32Array()
	var pb := PackedFloat32Array()
	pr.resize(count); pg.resize(count); pb.resize(count)
	for i in count:
		pr[i] = colors[i].r * 255.0
		pg[i] = colors[i].g * 255.0
		pb[i] = colors[i].b * 255.0
	var data := PackedByteArray()
	data.resize(n * n * n)
	var step := 255.0 / n
	var idx := 0
	for bi in n:
		var b := (bi + 0.5) * step
		for gi in n:
			var g := (gi + 0.5) * step
			for ri in n:
				var r := (ri + 0.5) * step
				var best := 0
				var best_d := INF
				for i in count:
					var rm := (r + pr[i]) * 0.5
					var dr := r - pr[i]
					var dg := g - pg[i]
					var db := b - pb[i]
					var d := (2.0 + rm / 256.0) * dr * dr + 4.0 * dg * dg + (2.0 + (255.0 - rm) / 256.0) * db * db
					if d < best_d:
						best_d = d
						best = i
				data[idx] = best
				idx += 1
	lut_data = data
	_lut_tex = null
	emit_changed()


## 3D texture (R8) holding palette indices. Sample with filter_nearest.
func get_lut_texture() -> ImageTexture3D:
	if _lut_tex:
		return _lut_tex
	if not has_lut():
		bake_lut()
	var n := lut_size
	var slices: Array[Image] = []
	var slice_bytes := n * n
	for z in n:
		var img := Image.create_from_data(n, n, false, Image.FORMAT_R8, lut_data.slice(z * slice_bytes, (z + 1) * slice_bytes))
		slices.append(img)
	_lut_tex = ImageTexture3D.new()
	_lut_tex.create(Image.FORMAT_R8, n, n, n, false, slices)
	return _lut_tex


## 256x1 RGBA texture: texel i = colour i (unused entries repeat the last).
func get_palette_texture() -> ImageTexture:
	if _palette_tex:
		return _palette_tex
	var img := Image.create(MAX_COLORS, 1, false, Image.FORMAT_RGBA8)
	for i in MAX_COLORS:
		img.set_pixel(i, 0, colors[mini(i, colors.size() - 1)] if colors.size() > 0 else Color.BLACK)
	_palette_tex = ImageTexture.create_from_image(img)
	return _palette_tex


# --------------------------------------------------------------------------
# Image quantisation (offline, used by the sprite baker)
# --------------------------------------------------------------------------

enum Dither { NONE, ORDERED, FLOYD_STEINBERG }

const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## Maps every opaque pixel of [param img] (RGBA8) onto the palette in place.
## [param strength] scales the ordered-dither offset (palette spacing units).
func quantize_image(img: Image, dither: Dither = Dither.NONE, strength: float = 1.0) -> void:
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	if dither == Dither.FLOYD_STEINBERG:
		_quantize_fs(img, w, h, strength)
		return
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			if dither == Dither.ORDERED:
				var t: float = (BAYER4[(y & 3) * 4 + (x & 3)] + 0.5) / 16.0 - 0.5
				var o: float = t * strength * 0.12
				c = Color(clampf(c.r + o, 0, 1), clampf(c.g + o, 0, 1), clampf(c.b + o, 0, 1), c.a)
			var p := colors[lookup_index(c)]
			img.set_pixel(x, y, Color(p.r, p.g, p.b, c.a))


func _quantize_fs(img: Image, w: int, h: int, strength: float) -> void:
	var buf := PackedFloat32Array()
	buf.resize(w * h * 3)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var i := (y * w + x) * 3
			buf[i] = c.r; buf[i + 1] = c.g; buf[i + 2] = c.b
	for y in h:
		for x in w:
			var a := img.get_pixel(x, y).a
			if a <= 0.0:
				continue
			var i := (y * w + x) * 3
			var c := Color(clampf(buf[i], 0, 1), clampf(buf[i + 1], 0, 1), clampf(buf[i + 2], 0, 1))
			var p := colors[lookup_index(c)]
			img.set_pixel(x, y, Color(p.r, p.g, p.b, a))
			var er := (c.r - p.r) * strength
			var eg := (c.g - p.g) * strength
			var eb := (c.b - p.b) * strength
			# Error only spreads into opaque neighbours so silhouettes stay clean.
			for k in [[1, 0, 7.0], [-1, 1, 3.0], [0, 1, 5.0], [1, 1, 1.0]]:
				var nx: int = x + k[0]
				var ny: int = y + k[1]
				if nx < 0 or nx >= w or ny >= h or img.get_pixel(nx, ny).a <= 0.0:
					continue
				var j := (ny * w + nx) * 3
				var f: float = k[2] / 16.0
				buf[j] += er * f; buf[j + 1] += eg * f; buf[j + 2] += eb * f


# --------------------------------------------------------------------------
# Palette generation
# --------------------------------------------------------------------------

## Median-cut palette from the opaque pixels of [param images]. This is how
## the classic games got per-act palettes: collect all art, cut the colour
## cube. [param reserved] colours (e.g. pure black, a fire ramp) are kept
## first and the rest of the budget is filled from the images.
## [param tints]: extra copies of the sampled pixels multiplied by each
## colour join the median cut. Use the scene's ambient light colour(s) so the
## palette also covers what lighting produces (e.g. dark blue night tones).
static func from_images(images: Array, count: int = 256, reserved: PackedColorArray = PackedColorArray(),
		tints: PackedColorArray = PackedColorArray()) -> RetroPalette:
	var all := PackedByteArray()
	for im in images:
		var img: Image = (im as Image).duplicate()
		img.convert(Image.FORMAT_RGBA8)
		var d := img.get_data()
		for i in range(0, d.size(), 4):
			if d[i + 3] >= 128:
				all.append(d[i]); all.append(d[i + 1]); all.append(d[i + 2])
	# Subsample huge inputs so the GDScript sort stays fast (~60k pixels).
	var n_px := all.size() / 3
	if n_px > 60000:
		var stride := int(ceil(n_px / 60000.0))
		var sub := PackedByteArray()
		for i in range(0, n_px, stride):
			sub.append(all[i * 3]); sub.append(all[i * 3 + 1]); sub.append(all[i * 3 + 2])
		all = sub
	var base := all.duplicate()
	for t in tints:
		for i in range(0, base.size(), 3):
			all.append(int(base[i] * t.r)); all.append(int(base[i + 1] * t.g)); all.append(int(base[i + 2] * t.b))
	var budget := maxi(1, count - reserved.size())
	var boxes: Array = [all]
	while boxes.size() < budget:
		# Split the box with the widest channel range (weighted by size).
		var best_i := -1
		var best_score := -1.0
		var best_ch := 0
		for bi in boxes.size():
			var b: PackedByteArray = boxes[bi]
			if b.size() < 6:
				continue
			var mn := [255, 255, 255]
			var mx := [0, 0, 0]
			for i in range(0, b.size(), 3):
				for ch in 3:
					mn[ch] = mini(mn[ch], b[i + ch]); mx[ch] = maxi(mx[ch], b[i + ch])
			for ch in 3:
				var score := float(mx[ch] - mn[ch]) * sqrt(b.size() / 3.0)
				if score > best_score:
					best_score = score; best_i = bi; best_ch = ch
		if best_i < 0 or best_score <= 0.0:
			break
		var box: PackedByteArray = boxes[best_i]
		var trip: Array = []
		for i in range(0, box.size(), 3):
			trip.append(Vector3i(box[i], box[i + 1], box[i + 2]))
		var ch := best_ch
		trip.sort_custom(func(a: Vector3i, b: Vector3i): return a[ch] < b[ch])
		var half := trip.size() / 2
		var lo := PackedByteArray()
		var hi := PackedByteArray()
		for i in trip.size():
			var v: Vector3i = trip[i]
			var dst := lo if i < half else hi
			dst.append(v.x); dst.append(v.y); dst.append(v.z)
		boxes[best_i] = lo
		boxes.append(hi)
	var cols := PackedColorArray(reserved)
	for b in boxes:
		var box: PackedByteArray = b
		if box.is_empty():
			continue
		var s := Vector3()
		for i in range(0, box.size(), 3):
			s += Vector3(box[i], box[i + 1], box[i + 2])
		s /= box.size() / 3.0
		cols.append(Color8(int(s.x), int(s.y), int(s.z)))
	# Sort by luminance (reserved entries stay first) so ramps read nicely.
	var head := cols.slice(0, reserved.size())
	var tail := Array(cols.slice(reserved.size()))
	tail.sort_custom(func(a: Color, b: Color): return a.get_luminance() < b.get_luminance())
	head.append_array(PackedColorArray(tail))
	var pal := RetroPalette.new()
	pal.colors = head
	return pal
