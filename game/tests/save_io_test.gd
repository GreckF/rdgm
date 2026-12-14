extends SceneTree
## Round-trip test for SaveIO: godot --headless --path game -s res://tests/save_io_test.gd

func _initialize() -> void:
	await process_frame
	var gs: Node = root.get_node("GS")
	gs.day = 4
	gs.km_total = 123.4
	gs.inv["water"] = 3
	var d: Dictionary = gs.to_dict()
	var code: String = SaveIO.encode(d)
	print("code length: ", code.length())
	var r: Dictionary = SaveIO.decode(code)
	print("decode ok: ", r["ok"], "  ", SaveIO.summary(r["data"]))
	print("json ok: ", SaveIO.decode(JSON.stringify(d, "\t"))["ok"])
	print("wrapped ok: ", SaveIO.decode("  " + code.insert(40, "\n") + " \n")["ok"])
	print("bad prefix: ", SaveIO.decode("hello")["err"])
	print("truncated: ", SaveIO.decode(code.left(60))["ok"])
	print("missing: ", SaveIO.decode("{\"day\":1}")["err"])
	print("same: ", JSON.stringify(r["data"]) == JSON.stringify(JSON.parse_string(JSON.stringify(d))))
	quit()
