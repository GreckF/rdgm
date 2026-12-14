@tool
extends ScrollContainer
## RetroIso editor dock: bake Blender renders into sprite sets / tile sets,
## build palettes from renders, and configure the project.

const ProjectSetup := preload("res://addons/retro_iso/editor/project_setup.gd")

var _manifest: LineEdit
var _palette_picker: EditorResourcePicker
var _kind: OptionButton
var _dither: OptionButton
var _dither_strength: SpinBox
var _alpha: SpinBox
var _output: LineEdit
var _status: Label
var _pal_colors: SpinBox
var _pal_out: LineEdit
var _res: OptionButton
var _file_dialog: EditorFileDialog
var _dialog_target: LineEdit

const RESOLUTIONS := [Vector2i(640, 360), Vector2i(640, 480), Vector2i(800, 600), Vector2i(480, 270)]


func _ready() -> void:
	custom_minimum_size = Vector2(220, 0)
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(box)

	_file_dialog = EditorFileDialog.new()
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)

	_header(box, "Bake renders")
	_manifest = _path_row(box, "Manifest (manifest.json)", EditorFileDialog.FILE_MODE_OPEN_FILE, EditorFileDialog.ACCESS_FILESYSTEM, ["*.json ; Render manifest"])
	box.add_child(_label("Palette"))
	_palette_picker = EditorResourcePicker.new()
	_palette_picker.base_type = "RetroPalette"
	box.add_child(_palette_picker)
	_kind = _option(box, "Output kind", ["Sprite set (actors, props)", "Tile set (floor tiles)"])
	_dither = _option(box, "Dither", ["None", "Ordered (Bayer)", "Floyd-Steinberg"])
	_dither_strength = _spin(box, "Dither strength", 0.0, 2.0, 0.05, 1.0)
	_alpha = _spin(box, "Alpha threshold", 0.05, 0.95, 0.05, 0.5)
	_output = _path_row(box, "Output (.res)", EditorFileDialog.FILE_MODE_SAVE_FILE, EditorFileDialog.ACCESS_RESOURCES, ["*.res ; Resource"])
	var bake := Button.new()
	bake.text = "Bake"
	bake.pressed.connect(_on_bake)
	box.add_child(bake)

	_header(box, "Palette from renders")
	_pal_colors = _spin(box, "Colours", 8, 256, 1, 256)
	_pal_out = _path_row(box, "Output palette (.tres)", EditorFileDialog.FILE_MODE_SAVE_FILE, EditorFileDialog.ACCESS_RESOURCES, ["*.tres ; Resource"])
	var gen := Button.new()
	gen.text = "Generate from manifest renders"
	gen.tooltip_text = "Median-cut palette from every render of the manifest above (comma-separate several manifests)."
	gen.pressed.connect(_on_gen_palette)
	box.add_child(gen)

	_header(box, "Project")
	_res = _option(box, "Base resolution", RESOLUTIONS.map(func(r): return "%dx%d" % [r.x, r.y]))
	var setup := Button.new()
	setup.text = "Configure pixel-perfect project"
	setup.pressed.connect(func(): ProjectSetup.apply(RESOLUTIONS[_res.selected]); _set_status("Project settings saved."))
	box.add_child(setup)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)


# --- UI helpers -------------------------------------------------------------

func _header(box: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	box.add_child(HSeparator.new())
	box.add_child(l)


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _option(box: Control, label: String, items: Array) -> OptionButton:
	box.add_child(_label(label))
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	box.add_child(o)
	return o


func _spin(box: Control, label: String, mn: float, mx: float, step: float, val: float) -> SpinBox:
	box.add_child(_label(label))
	var s := SpinBox.new()
	s.min_value = mn; s.max_value = mx; s.step = step; s.value = val
	box.add_child(s)
	return s


func _path_row(box: Control, label: String, mode: int, access: int, filters: Array) -> LineEdit:
	box.add_child(_label(label))
	var h := HBoxContainer.new()
	var e := LineEdit.new()
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := Button.new()
	b.text = "…"
	b.pressed.connect(func():
		_dialog_target = e
		_file_dialog.file_mode = mode
		_file_dialog.access = access
		_file_dialog.filters = PackedStringArray(filters)
		_file_dialog.popup_file_dialog())
	h.add_child(e)
	h.add_child(b)
	box.add_child(h)
	return e


func _on_file_selected(path: String) -> void:
	if _dialog_target:
		_dialog_target.text = path


func _set_status(t: String) -> void:
	_status.text = t
	print("RetroIso: ", t)


# --- actions ----------------------------------------------------------------

func _on_bake() -> void:
	var manifest := _manifest.text.strip_edges()
	var out := _output.text.strip_edges()
	if manifest.is_empty() or out.is_empty():
		_set_status("Set a manifest and an output path.")
		return
	var pal := _palette_picker.edited_resource as RetroPalette
	var opts := {
		"alpha_threshold": _alpha.value,
		"dither": _dither.selected,
		"dither_strength": _dither_strength.value,
		"quantize": pal != null,
	}
	_set_status("Baking…")
	await get_tree().process_frame
	var t := Time.get_ticks_msec()
	var res: Resource
	if _kind.selected == 0:
		res = RetroIsoBaker.bake_sprite_set(manifest, pal, opts)
	else:
		res = RetroIsoBaker.bake_tileset(manifest, pal, opts)
	if res == null:
		_set_status("Bake failed - see the Output panel.")
		return
	var err := ResourceSaver.save(res, out)
	if err != OK:
		_set_status("Could not save %s (%s)" % [out, error_string(err)])
		return
	EditorInterface.get_resource_filesystem().scan()
	_set_status("Baked %s in %.1fs." % [out, (Time.get_ticks_msec() - t) / 1000.0])


func _on_gen_palette() -> void:
	var manifests := PackedStringArray()
	for m in _manifest.text.split(","):
		if m.strip_edges() != "":
			manifests.append(m.strip_edges())
	var out := _pal_out.text.strip_edges()
	if manifests.is_empty() or out.is_empty():
		_set_status("Set the manifest(s) above and an output palette path.")
		return
	_set_status("Collecting renders…")
	await get_tree().process_frame
	var imgs := RetroIsoBaker.collect_images(manifests)
	var pal := RetroPalette.from_images(imgs, int(_pal_colors.value), PackedColorArray([Color.BLACK]))
	pal.bake_lut()
	var err := ResourceSaver.save(pal, out)
	if err == OK:
		EditorInterface.get_resource_filesystem().scan()
		_palette_picker.edited_resource = pal
	_set_status("Palette with %d colours saved to %s." % [pal.size(), out] if err == OK else "Save failed: %s" % error_string(err))
