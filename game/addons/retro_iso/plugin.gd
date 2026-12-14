@tool
extends EditorPlugin

const Dock := preload("res://addons/retro_iso/editor/retro_iso_dock.gd")
const PaletteImporter := preload("res://addons/retro_iso/editor/palette_importer.gd")
const ProjectSetup := preload("res://addons/retro_iso/editor/project_setup.gd")

var _dock: Control
var _importer: EditorImportPlugin


func _enter_tree() -> void:
	# Lit shaders read global uniforms; make sure the project declares them.
	if RetroLighting.register_project_settings():
		ProjectSettings.save()
	_importer = PaletteImporter.new()
	add_import_plugin(_importer)
	_dock = Dock.new()
	_dock.name = "RetroIso"
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)
	add_tool_menu_item("RetroIso: Configure Project (640x360 pixel-perfect)", func(): ProjectSetup.apply(Vector2i(640, 360)))


func _exit_tree() -> void:
	remove_tool_menu_item("RetroIso: Configure Project (640x360 pixel-perfect)")
	if _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
	if _importer:
		remove_import_plugin(_importer)
		_importer = null
