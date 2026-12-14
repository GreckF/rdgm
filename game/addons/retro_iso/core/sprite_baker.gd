@tool
class_name RetroIsoBaker
extends RefCounted
## Turns a Blender render manifest (render_iso_sprites.py) into game data:
## an [IsoSpriteSet] for actors/props, or a [TileSet] for floor tiles.
##
## Per frame it: thresholds alpha to 1 bit (crisp silhouettes), maps colours
## onto the palette (optionally dithered), trims to the opaque bounds,
## de-duplicates identical frames and shelf-packs everything into atlas pages
## that are embedded losslessly in the output resource.
##
## Usable from the editor dock, from the CLI (cli/retro_iso_cli.gd) or from
## your own @tool scripts.

const DEFAULT_OPTIONS := {
	"alpha_threshold": 0.5,     # 0..1, below = transparent
	"shadow_threshold": 0.25,   # shadow-pass alpha that counts as shadow
	"quantize": true,           # map colours onto the palette at bake time
	"dither": RetroPalette.Dither.NONE,
	"dither_strength": 1.0,
	"page_size": 1024,
	"padding": 1,
	"layers": [],               # restrict to these layers (empty = all)
	# Colour that semi-transparent edge pixels are blended towards before the
	# alpha cut (null = off). Black gives the thin dark fringe of sprites that
	# were rendered on black and colour-keyed; use with alpha_threshold ~0.3.
	"matte": null,
}


static func _opts(options: Dictionary) -> Dictionary:
	var o := DEFAULT_OPTIONS.duplicate()
	o.merge(options, true)
	return o


static func load_manifest(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("RetroIso: cannot open manifest %s" % path)
		return {}
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or data.get("format", "") != "retro_iso_manifest":
		push_error("RetroIso: %s is not a retro_iso manifest" % path)
		return {}
	data["_dir"] = path.get_base_dir()
	return data


static func frame_path(m: Dictionary, layer: String, action: String, dir: int, frame: int) -> String:
	return m["_dir"].path_join("%s/%s/d%02d_f%03d.png" % [layer, action, dir, frame])


## Every opaque render referenced by the manifests (for palette generation).
static func collect_images(manifest_paths: PackedStringArray) -> Array:
	var out := []
	for p in manifest_paths:
		var m := load_manifest(p)
		if m.is_empty():
			continue
		for layer in m["layers"]:
			for a in m["actions"]:
				for d in int(m["directions"]):
					for f in int(a["frames"]):
						var img := Image.load_from_file(frame_path(m, layer, a["name"], d, f))
						if img:
							out.append(img)
	return out


# ---------------------------------------------------------------------------
# per-frame processing
# ---------------------------------------------------------------------------

static func process_color_frame(img: Image, palette: RetroPalette, o: Dictionary) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	var thr: float = o["alpha_threshold"]
	var data := img.get_data()
	var matte = o.get("matte")
	var mr := 0; var mg := 0; var mb := 0
	if matte is Color:
		mr = (matte as Color).r8; mg = (matte as Color).g8; mb = (matte as Color).b8
	for i in range(3, data.size(), 4):
		if data[i] >= int(thr * 255.0):
			if matte is Color and data[i] < 255:
				var a := data[i] / 255.0
				data[i - 3] = int(data[i - 3] * a + mr * (1.0 - a))
				data[i - 2] = int(data[i - 2] * a + mg * (1.0 - a))
				data[i - 1] = int(data[i - 1] * a + mb * (1.0 - a))
			data[i] = 255
		else:
			data[i - 3] = 0; data[i - 2] = 0; data[i - 1] = 0; data[i] = 0
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	if palette and o["quantize"]:
		palette.quantize_image(img, o["dither"], o["dither_strength"])
	return img


static func process_shadow_frame(img: Image, o: Dictionary) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	var thr := int(float(o["shadow_threshold"]) * 255.0)
	var data := img.get_data()
	for i in range(0, data.size(), 4):
		var s: int = 255 if data[i + 3] >= thr else 0
		data[i] = 0; data[i + 1] = 0; data[i + 2] = 0; data[i + 3] = s
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	return img


# ---------------------------------------------------------------------------
# sprite sets
# ---------------------------------------------------------------------------

## Bakes a manifest into an [IsoSpriteSet]. Returns null on error.
static func bake_sprite_set(manifest_path: String, palette: RetroPalette, options: Dictionary = {}) -> IsoSpriteSet:
	var o := _opts(options)
	var m := load_manifest(manifest_path)
	if m.is_empty():
		return null
	if palette and o["quantize"] and not palette.has_lut():
		palette.bake_lut()

	var layers: Array = m["layers"].duplicate()
	if not o["layers"].is_empty():
		layers = layers.filter(func(l): return l in o["layers"])
	var all_layers := layers.duplicate()
	if m.get("shadow", false):
		all_layers.append(IsoSpriteSet.SHADOW_LAYER)

	var dirs := int(m["directions"])
	var entries := []          # {key, idx, img, ox, oy}
	var unique := {}           # hash -> entry index (dedupe)
	var uniq_imgs := []        # [Image]
	var frame_refs := {}       # key -> Array of [uniq_index, ox, oy] (or null)

	for layer in all_layers:
		for a in m["actions"]:
			var key: String = "%s|%s" % [layer, a["name"]]
			var refs := []
			for d in dirs:
				for f in int(a["frames"]):
					var p := frame_path(m, layer, a["name"], d, f)
					var img := Image.load_from_file(p)
					if img == null:
						push_warning("RetroIso: missing frame %s" % p)
						refs.append(null)
						continue
					if layer == IsoSpriteSet.SHADOW_LAYER:
						process_shadow_frame(img, o)
					else:
						process_color_frame(img, palette, o)
					var used := img.get_used_rect()
					if used.size.x <= 0 or used.size.y <= 0:
						refs.append(null)
						continue
					var sub := img.get_region(used)
					var h := hash([sub.get_width(), sub.get_height(), sub.get_data()])
					var ui: int
					if unique.has(h):
						ui = unique[h]
					else:
						ui = uniq_imgs.size()
						unique[h] = ui
						uniq_imgs.append(sub)
					refs.append([ui, used.position.x, used.position.y])
			frame_refs[key] = refs

	var packed := _pack(uniq_imgs, int(o["page_size"]), int(o["padding"]))
	var sset := IsoSpriteSet.new()
	sset.directions = dirs
	sset.frame_size = Vector2i(m["frame_size"][0], m["frame_size"][1])
	sset.anchor = Vector2(m["anchor"][0], m["anchor"][1])
	sset.layers = PackedStringArray(layers)
	for a in m["actions"]:
		sset.actions[a["name"]] = {"fps": float(a["fps"]), "loop": bool(a["loop"]), "frames": int(a["frames"])}
	sset.pages = packed["textures"]
	for key in frame_refs:
		var arr := PackedInt32Array()
		for r in frame_refs[key]:
			if r == null:
				arr.append_array([-1, 0, 0, 0, 0, 0, 0])
				continue
			var place: Array = packed["places"][r[0]]
			var img: Image = uniq_imgs[r[0]]
			arr.append_array([place[0], place[1], place[2], img.get_width(), img.get_height(), r[1], r[2]])
		sset.frames[key] = arr
	sset.meta = {
		"source": manifest_path,
		"elevation": m.get("elevation", 30),
		"pixels_per_unit": m.get("pixels_per_unit", 45.2548),
		"unique_frames": uniq_imgs.size(),
	}
	# Ground outlines of static props (screen px around the anchor), for
	# IsoSlicedProp.
	if m.has("footprints"):
		var fp := {}
		for l: String in m["footprints"]:
			var poly := PackedVector2Array()
			for p in m["footprints"][l]:
				poly.append(Vector2(p[0], p[1]))
			fp[l] = poly
		sset.meta["footprints"] = fp
	# Named attachment points (lanterns, chimneys...), layer -> name ->
	# Vector3(x, y of the ground point below, height), screen pixels.
	if m.has("markers"):
		var mk := {}
		for l: String in m["markers"]:
			mk[l] = {}
			for k: String in m["markers"][l]:
				var p: Array = m["markers"][l][k]
				mk[l][k] = Vector3(p[0], p[1], p[2] if p.size() > 2 else 0.0)
		sset.meta["markers"] = mk
	return sset


## Shelf packer. Returns {"textures": Array[Texture2D], "places": [[page, x, y], ...]}.
static func _pack(imgs: Array, page_size: int, pad: int) -> Dictionary:
	var order := range(imgs.size())
	order.sort_custom(func(a, b): return imgs[a].get_height() > imgs[b].get_height())
	var places := []
	places.resize(imgs.size())
	var pages: Array[Image] = []
	var x := page_size
	var y := 0
	var shelf_h := 0
	var page := -1
	for i in order:
		var img: Image = imgs[i]
		var w := img.get_width()
		var h := img.get_height()
		if w + pad > page_size or h + pad > page_size:
			page_size = maxi(w, h) + pad * 2  # oversized frame: grow pages
		if x + w + pad > page_size:
			x = pad
			y += shelf_h + pad
			shelf_h = 0
		if page < 0 or y + h + pad > page_size:
			pages.append(Image.create(page_size, page_size, false, Image.FORMAT_RGBA8))
			page = pages.size() - 1
			x = pad
			y = pad
			shelf_h = 0
		pages[page].blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(x, y))
		places[i] = [page, x, y]
		x += w + pad
		shelf_h = maxi(shelf_h, h)
	var textures: Array[Texture2D] = []
	for p in pages:
		textures.append(_crop_page(p))
	return {"textures": textures, "places": places}


static func _crop_page(img: Image) -> Texture2D:
	# Shrink the last page to what is used (keeps the origin so places hold).
	var used := img.get_used_rect()
	var w := nearest_po2(used.end.x + 1)
	var h := nearest_po2(used.end.y + 1)
	if w < img.get_width() or h < img.get_height():
		img = img.get_region(Rect2i(0, 0, mini(w, img.get_width()), mini(h, img.get_height())))
	var tex := PortableCompressedTexture2D.new()
	tex.keep_compressed_buffer = true  # needed to save it outside the editor
	tex.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	return tex


# ---------------------------------------------------------------------------
# tile sets
# ---------------------------------------------------------------------------

## Bakes a directions == 1 manifest where every layer is a tile variant
## (frame 0 of the first action) into a [TileSet].
##
## Options (besides the colour ones):
## - "shape": "iso" (diamond, layout DIAMOND_DOWN) or "square" (rectangular
##   oblique grid). Default: "iso" if the render used the 45 deg prop azimuth,
##   else "square".
## - "slice": Vector2i(cols, rows) - cut every layer into cols x rows tiles.
##   Render a whole terrain *sheet* (e.g. 8x8 tiles in one image) so tiles
##   are seamless inside the sheet; paint with [method sheet_coords].
## - "tile_size": Vector2i, default frame size / slice (iso: 64x32).
## Each layer occupies slice.y rows of the atlas, in manifest order.
## Unsliced tiles keep their full frame (tall tiles work); texture_origin
## aligns the manifest anchor with the tile centre.
static func bake_tileset(manifest_path: String, palette: RetroPalette, options: Dictionary = {}) -> TileSet:
	var o := _opts(options)
	var m := load_manifest(manifest_path)
	if m.is_empty():
		return null
	if palette and o["quantize"] and not palette.has_lut():
		palette.bake_lut()
	var fw: int = m["frame_size"][0]
	var fh: int = m["frame_size"][1]
	var action: String = m["actions"][0]["name"]
	var layers: Array = m["layers"]
	var slice: Vector2i = o.get("slice", Vector2i.ONE)
	var shape: String = o.get("shape", "iso" if is_equal_approx(float(m.get("prop_azimuth", 45.0)), 45.0) else "square")
	var cell := Vector2i(fw / slice.x, fh / slice.y)
	var tile_size: Vector2i = o.get("tile_size", Vector2i(IsoMath.TILE_W, IsoMath.TILE_H) if shape == "iso" and slice == Vector2i.ONE else cell)

	var cols := slice.x if slice != Vector2i.ONE else layers.size()
	var atlas_size := Vector2i(fw, fh * layers.size()) if slice != Vector2i.ONE else Vector2i(fw * layers.size(), fh)
	var atlas := Image.create(atlas_size.x, atlas_size.y, false, Image.FORMAT_RGBA8)
	for i in layers.size():
		var img := Image.load_from_file(frame_path(m, layers[i], action, 0, 0))
		if img == null:
			push_error("RetroIso: missing tile %s" % layers[i])
			return null
		process_color_frame(img, palette, o)
		var dst := Vector2i(0, i * fh) if slice != Vector2i.ONE else Vector2i(i * fw, 0)
		atlas.blit_rect(img, Rect2i(0, 0, fw, fh), dst)
	var tex := PortableCompressedTexture2D.new()
	tex.keep_compressed_buffer = true
	tex.create_from_image(atlas, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)

	var ts := TileSet.new()
	if shape == "iso":
		ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
		ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	else:
		ts.tile_shape = TileSet.TILE_SHAPE_SQUARE
	ts.tile_size = tile_size
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = cell if slice != Vector2i.ONE else Vector2i(fw, fh)
	ts.add_source(src, 0)
	var origin := Vector2i.ZERO
	if slice == Vector2i.ONE:
		var anchor := Vector2(m["anchor"][0], m["anchor"][1])
		origin = Vector2i((anchor - Vector2(fw, fh) * 0.5).round())
	var grid := atlas_size / src.texture_region_size
	for y in grid.y:
		for x in grid.x:
			src.create_tile(Vector2i(x, y))
			src.get_tile_data(Vector2i(x, y), 0).texture_origin = origin
	ts.set_meta("retro_iso_tiles", PackedStringArray(layers))
	ts.set_meta("retro_iso_slice", slice)
	return ts


## Atlas coords for painting map cell [param cell] with sheet [param sheet]
## of a sliced tile set, so neighbouring cells use neighbouring pieces of the
## sheet and the ground stays seamless.
static func sheet_coords(ts: TileSet, sheet: int, cell: Vector2i) -> Vector2i:
	var slice: Vector2i = ts.get_meta("retro_iso_slice", Vector2i.ONE)
	if slice == Vector2i.ONE:
		return Vector2i(sheet, 0)
	return Vector2i(posmod(cell.x, slice.x), sheet * slice.y + posmod(cell.y, slice.y))


# ---------------------------------------------------------------------------
# palette-cycling ramp images
# ---------------------------------------------------------------------------

## Converts an image (e.g. a flame or water render) into a ramp image for
## [RetroCycleSprite]: R = G = B = luminance, remapped so the darkest opaque
## pixel is 0 and the brightest is 1; alpha is thresholded to 1 bit.
static func make_ramp_image(img: Image, alpha_threshold := 0.5) -> Image:
	img.convert(Image.FORMAT_RGBA8)
	var lo := 1.0
	var hi := 0.0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a >= alpha_threshold:
				lo = minf(lo, c.get_luminance()); hi = maxf(hi, c.get_luminance())
	var out := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < alpha_threshold:
				continue
			var t := clampf((c.get_luminance() - lo) / maxf(hi - lo, 0.001), 0.0, 1.0)
			out.set_pixel(x, y, Color(t, t, t, 1.0))
	return out
