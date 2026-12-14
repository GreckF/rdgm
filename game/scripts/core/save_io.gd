class_name SaveIO
## Save export/import: a portable "save code" (prefix + base64 of gzipped JSON),
## plus file download/upload and clipboard that work in the web build
## (JavaScriptBridge) and on desktop (native file dialogs).

const PREFIX := "GLQS1:"

static var _js_keep := {}   # keep JS callbacks alive until they fire


# --- encoding --------------------------------------------------------------

static func encode(d: Dictionary) -> String:
	var raw := JSON.stringify(d).to_utf8_buffer()
	return PREFIX + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_GZIP))


## Accepts a save code or raw save JSON (as in a downloaded .json file).
## Returns {"ok": true, "data": Dictionary} or {"ok": false, "err": String}.
static func decode(text: String) -> Dictionary:
	var s := text.strip_edges()
	var json := ""
	if s.begins_with("{"):
		json = s
	elif s.begins_with(PREFIX):
		var b64 := s.substr(PREFIX.length()).replace("\n", "").replace("\r", "").replace(" ", "")
		var bytes := Marshalls.base64_to_raw(b64)
		if bytes.is_empty():
			return {"ok": false, "err": "存档码不完整或已损坏"}
		var plain := bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
		if plain.is_empty():
			return {"ok": false, "err": "存档码不完整或已损坏"}
		json = plain.get_string_from_utf8()
	elif s == "":
		return {"ok": false, "err": "没有内容"}
	else:
		return {"ok": false, "err": "这不是《公路求生》的存档码（应以 %s 开头）" % PREFIX}
	var j := JSON.new()
	if j.parse(json) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return {"ok": false, "err": "存档内容无法解析"}
	var d: Dictionary = j.data
	for k in ["day", "nick", "km_total", "inv"]:
		if not d.has(k):
			return {"ok": false, "err": "存档缺少字段：%s" % k}
	var gs: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GS")
	if gs and int(d.get("version", 1)) > int(gs.SAVE_VERSION):
		return {"ok": false, "err": "这个存档来自更新的游戏版本，请先刷新页面"}
	return {"ok": true, "data": d}


static func summary(d: Dictionary) -> String:
	var m := int(d.get("minute", 0))
	return "第%d天 %02d:%02d · %s · 总里程 %d km · 求生币 %s" % [
		int(d.get("day", 1)), m / 60, m % 60, str(d.get("nick", "?")),
		int(d.get("km_total", 0)), int(d.get("coins", 0))]


static func write_slot(d: Dictionary, slot := "auto") -> bool:
	var f := FileAccess.open("user://save_%s.json" % slot, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(d))
	return true


static func read_slot(slot := "auto") -> Dictionary:
	var p := "user://save_%s.json" % slot
	if not FileAccess.file_exists(p):
		return {}
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(p)) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return {}
	return j.data


static func file_name(d: Dictionary) -> String:
	var t := Time.get_datetime_dict_from_system()
	return "公路求生_第%d天_%04d%02d%02d_%02d%02d.json" % [int(d.get("day", 1)),
		t.year, t.month, t.day, t.hour, t.minute]


# --- clipboard -------------------------------------------------------------

static func copy(text: String) -> void:
	DisplayServer.clipboard_set(text)


## Reads the system clipboard; calls cb(text) ("" when refused/empty).
static func paste(cb: Callable) -> void:
	if OS.has_feature("web") and _js_available():
		var done := JavaScriptBridge.create_callback(func(args: Array):
			cb.call(str(args[0]) if args.size() > 0 else ""))
		_js_keep["paste"] = done
		var win: JavaScriptObject = JavaScriptBridge.get_interface("window")
		win.godotRoadPaste = done
		JavaScriptBridge.eval("""(function(){
			var cb = window.godotRoadPaste;
			if (!navigator.clipboard || !navigator.clipboard.readText) { cb(''); return; }
			navigator.clipboard.readText().then(function(t){ cb(t || ''); }, function(){ cb(''); });
		})()""", true)
	else:
		cb.call(DisplayServer.clipboard_get())


# --- files -----------------------------------------------------------------

## Saves `text` as a file. Returns a short message for the player.
static func download(text: String, name: String) -> String:
	if OS.has_feature("web") and _js_available():
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), name, "application/json")
		return "已下载 %s（在浏览器的下载列表里）" % name
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("导出存档", OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), name,
			false, DisplayServer.FILE_DIALOG_MODE_SAVE_FILE, PackedStringArray(["*.json"]),
			func(ok: bool, paths: PackedStringArray, _i: int):
				if ok and paths.size() > 0:
					var f := FileAccess.open(paths[0], FileAccess.WRITE)
					if f:
						f.store_string(text))
		return "请在弹出的窗口里选择保存位置"
	var p := "user://" + name
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f:
		f.store_string(text)
	return "已保存到 " + ProjectSettings.globalize_path(p)


## Lets the player pick a .json/.txt file; calls cb(text) with its contents.
static func pick_file(cb: Callable) -> void:
	if OS.has_feature("web") and _js_available():
		var done := JavaScriptBridge.create_callback(func(args: Array):
			cb.call(str(args[0]) if args.size() > 0 else ""))
		_js_keep["file"] = done
		var win: JavaScriptObject = JavaScriptBridge.get_interface("window")
		win.godotRoadFile = done
		JavaScriptBridge.eval("""(function(){
			var i = document.createElement('input');
			i.type = 'file';
			i.accept = '.json,.txt,application/json,text/plain';
			i.style.display = 'none';
			i.onchange = function(){
				var f = i.files && i.files[0];
				if (!f) return;
				var r = new FileReader();
				r.onload = function(){ window.godotRoadFile(String(r.result || '')); };
				r.readAsText(f);
				i.remove();
			};
			document.body.appendChild(i);
			i.click();
		})()""", true)
		return
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("导入存档", OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), "",
			false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, PackedStringArray(["*.json, *.txt"]),
			func(ok: bool, paths: PackedStringArray, _i: int):
				if ok and paths.size() > 0:
					cb.call(FileAccess.get_file_as_string(paths[0])))


static func _js_available() -> bool:
	return OS.has_feature("web")
