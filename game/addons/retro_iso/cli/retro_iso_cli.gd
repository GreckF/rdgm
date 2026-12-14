extends SceneTree
## Headless RetroIso pipeline, for build scripts and CI.
##
##   godot --headless --path <project> --script res://addons/retro_iso/cli/retro_iso_cli.gd -- <command> [options]
##
## Commands:
##   bake-sprites  --manifest M.json --out res://x.res [--palette P] [--dither none|ordered|fs]
##                 [--dither-strength 1.0] [--alpha 0.5] [--layers a,b]
##                 [--matte 000000]   blend soft edges towards this colour before
##                 the alpha cut: dark fringe like colour-keyed classics
##   bake-tiles    --manifest M.json --out res://tiles.res [--palette P] [...same options]
##                 [--shape iso|square] [--slice 8x8]   (slice terrain sheets into tiles)
##   palette       --in file.gpl|.hex|.pal|.png --out res://pal.tres [--lut 32]
##   palette-from  --manifest a.json[,b.json] --out res://pal.tres [--colors 256]
##                 [--reserve palette.gpl:fire]   keep a named range (e.g. a fire
##                 ramp for palette cycling) from another palette; comma-separate
##                 several
##                 [--tint "r,g,b;r,g,b"]   also sample the renders multiplied by
##                 these ambient colours so lit/night tones get palette entries
##                 [--weight terrain:8]   manifests whose path contains "terrain"
##                 count 8 times (ground covers most of the screen)
##   setup-project [--width 640 --height 360]
##
## --palette accepts a saved RetroPalette (.tres/.res) or a raw palette file.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		_usage()
		quit(1)
		return
	var cmd := args[0]
	var o := _parse(args.slice(1))
	var code := 0
	match cmd:
		"bake-sprites", "bake-tiles":
			code = _bake(cmd == "bake-tiles", o)
		"palette":
			code = _palette(o)
		"palette-from":
			code = _palette_from(o)
		"setup-project":
			preload("res://addons/retro_iso/editor/project_setup.gd").apply(Vector2i(int(o.get("width", "640")), int(o.get("height", "360"))))
		_:
			_usage()
			code = 1
	quit(code)


func _usage() -> void:
	print((get_script() as GDScript).source_code.get_slice("extends SceneTree", 1).get_slice("\n\n\nfunc", 0))


func _parse(a: PackedStringArray) -> Dictionary:
	var o := {}
	var i := 0
	while i < a.size():
		if a[i].begins_with("--"):
			var k := a[i].substr(2)
			if i + 1 < a.size() and not a[i + 1].begins_with("--"):
				o[k] = a[i + 1]
				i += 1
			else:
				o[k] = "true"
		i += 1
	return o


func _abs(p: String) -> String:
	# Relative paths are taken relative to the shell's working directory.
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	return OS.get_environment("PWD").path_join(p)


func _load_palette(p: String) -> RetroPalette:
	if p.is_empty():
		return null
	p = _abs(p)
	if p.get_extension() in ["tres", "res"]:
		return load(p) as RetroPalette
	var pal := RetroPalette.load_from_file(p)
	if pal:
		pal.bake_lut()
	return pal


func _bake(tiles: bool, o: Dictionary) -> int:
	if not o.has("manifest") or not o.has("out"):
		printerr("need --manifest and --out")
		return 1
	var pal := _load_palette(o.get("palette", ""))
	var opts := {
		"alpha_threshold": float(o.get("alpha", "0.5")),
		"dither": {"none": 0, "ordered": 1, "fs": 2}.get(o.get("dither", "none"), 0),
		"dither_strength": float(o.get("dither-strength", "1.0")),
		"quantize": pal != null,
	}
	if o.has("matte"):
		opts["matte"] = Color.html(o["matte"])
	if o.has("shape"):
		opts["shape"] = o["shape"]
	if o.has("slice"):
		var sl: PackedStringArray = o["slice"].split("x")
		opts["slice"] = Vector2i(int(sl[0]), int(sl[1]))
	if o.has("layers"):
		opts["layers"] = Array(o["layers"].split(","))
	var t := Time.get_ticks_msec()
	var res: Resource = RetroIsoBaker.bake_tileset(_abs(o["manifest"]), pal, opts) if tiles else RetroIsoBaker.bake_sprite_set(_abs(o["manifest"]), pal, opts)
	if res == null:
		return 1
	var err := ResourceSaver.save(res, _abs(o["out"]))
	if err != OK:
		printerr("save failed: ", error_string(err))
		return 1
	var extra := ""
	if res is IsoSpriteSet:
		extra = " (%d unique frames, %d atlas page(s))" % [res.meta.get("unique_frames", 0), res.pages.size()]
	print("baked %s in %.1fs%s" % [o["out"], (Time.get_ticks_msec() - t) / 1000.0, extra])
	return 0


func _palette(o: Dictionary) -> int:
	var pal := RetroPalette.load_from_file(_abs(o.get("in", "")))
	if pal == null:
		return 1
	pal.lut_size = int(o.get("lut", "32"))
	var t := Time.get_ticks_msec()
	pal.bake_lut()
	print("%d colours, LUT %d^3 baked in %.1fs" % [pal.size(), pal.lut_size, (Time.get_ticks_msec() - t) / 1000.0])
	return 0 if ResourceSaver.save(pal, _abs(o["out"])) == OK else 1


func _palette_from(o: Dictionary) -> int:
	var ms := PackedStringArray()
	for m in o.get("manifest", "").split(","):
		ms.append(_abs(m))
	# --weight terrain:8,props:2  (manifests whose path contains the text count
	# N times: give big screen areas such as the ground their share of colours)
	var weights := {}
	for spec: String in (o.get("weight", "") as String).split(",", false):
		var kv := spec.split(":")
		weights[kv[0]] = maxi(1, int(kv[1]) if kv.size() > 1 else 1)
	var imgs := []
	for m in ms:
		var n := 1
		for key: String in weights:
			if key in m:
				n = weights[key]
		var part := RetroIsoBaker.collect_images(PackedStringArray([m]))
		for k in n:
			imgs.append_array(part)
	var reserved := PackedColorArray([Color.BLACK])
	var ranges := {}
	# --reserve a.gpl:fire,b.gpl:water  (several specs separated by commas)
	for spec: String in (o.get("reserve", "") as String).split(",", false):
		var cut := spec.rfind(":")
		var src := _load_palette(spec.substr(0, cut))
		var rname := spec.substr(cut + 1)
		if src == null or not src.ranges.has(rname):
			printerr("cannot reserve range '%s' from %s" % [rname, spec])
			return 1
		var r: Vector2i = src.ranges[rname]
		ranges[rname] = Vector2i(reserved.size(), r.y)
		reserved.append_array(src.colors.slice(r.x, r.x + r.y))
	# --tint "0.2,0.24,0.42;0.6,0.62,0.75"  (ambient colours the scene uses)
	var tints := PackedColorArray()
	for spec: String in (o.get("tint", "") as String).split(";", false):
		var c := spec.split_floats(",")
		if c.size() != 3:
			printerr("bad --tint '%s' (want r,g,b)" % spec)
			return 1
		tints.append(Color(c[0], c[1], c[2]))
	var pal := RetroPalette.from_images(imgs, int(o.get("colors", "256")), reserved, tints)
	pal.ranges = ranges
	pal.bake_lut()
	print("palette: %d colours from %d images" % [pal.size(), imgs.size()])
	return 0 if ResourceSaver.save(pal, _abs(o["out"])) == OK else 1
