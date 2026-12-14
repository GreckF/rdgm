@tool
extends EditorImportPlugin
## Imports .gpl (GIMP), .pal (JASC) and .hex (Lospec) palette files as
## ready-to-use RetroPalette resources, LUT baked at import time.


func _get_importer_name() -> String:
	return "retro_iso.palette"


func _get_visible_name() -> String:
	return "RetroIso Palette"


func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["gpl", "pal", "hex"])


func _get_save_extension() -> String:
	return "res"


func _get_resource_type() -> String:
	return "Resource"


func _get_priority() -> float:
	return 1.0


func _get_import_order() -> int:
	return 0


func _get_preset_count() -> int:
	return 1


func _get_preset_name(_i: int) -> String:
	return "Default"


func _get_import_options(_path: String, _preset: int) -> Array[Dictionary]:
	return [{
		"name": "lut_size",
		"default_value": 32,
		"property_hint": PROPERTY_HINT_ENUM,
		"hint_string": "16:16,32:32,64:64",
	}]


func _get_option_visibility(_path: String, _option: StringName, _options: Dictionary) -> bool:
	return true


func _import(source_file: String, save_path: String, options: Dictionary, _platform_variants: Array[String], _gen_files: Array[String]) -> Error:
	var pal := RetroPalette.load_from_file(source_file)
	if pal == null:
		return ERR_PARSE_ERROR
	pal.lut_size = int(options.get("lut_size", 32))
	pal.bake_lut()
	return ResourceSaver.save(pal, "%s.%s" % [save_path, _get_save_extension()])
