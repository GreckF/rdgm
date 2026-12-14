extends Node
## Sound hooks. Every sound has an id; the file is res://assets/audio/<id>.ogg
## (or .wav / .mp3). Missing files are silent, so the game runs before the
## audio lands. The list of ids and what each should sound like is in
## design/audio.md.

const BUSES := ["Master"]
var _cache := {}
var _loops := {}          # id -> AudioStreamPlayer
var music_player: AudioStreamPlayer
var volume_sfx := 0.8
var volume_music := 0.5


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	music_player = AudioStreamPlayer.new()
	add_child(music_player)


## A sound may come in variants: <id>.ogg, <id>_2.ogg, <id>_3.ogg ...;
## each play picks one at random.
func _variants(id: String) -> Array:
	if _cache.has(id):
		return _cache[id]
	var out: Array = []
	for i in range(1, 9):
		var base := id if i == 1 else "%s_%d" % [id, i]
		var found := false
		for ext in ["ogg", "wav", "mp3"]:
			var p := "res://assets/audio/%s.%s" % [base, ext]
			if ResourceLoader.exists(p):
				out.append(load(p))
				found = true
				break
		if not found and i > 1:
			break
	_cache[id] = out
	return out


func _stream(id: String) -> AudioStream:
	var v := _variants(id)
	return null if v.is_empty() else v[randi() % v.size()]


func has(id: String) -> bool:
	return _stream(id) != null


## One-shot sound, slightly varied in pitch so repeats don't sound canned.
func play(id: String, vol := 1.0, pitch_var := 0.06) -> void:
	var s := _stream(id)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = linear_to_db(maxf(0.001, vol * volume_sfx))
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


## A looping sound (engine, rain, wind); call again with on=false to stop.
func loop(id: String, on: bool, vol := 1.0, pitch := 1.0) -> void:
	if not on:
		if _loops.has(id):
			(_loops[id] as AudioStreamPlayer).queue_free()
			_loops.erase(id)
		return
	var p: AudioStreamPlayer = _loops.get(id)
	if p == null:
		var s := _stream(id)
		if s == null:
			return
		p = AudioStreamPlayer.new()
		p.stream = s
		# engine / wind stop while the game is paused (光屏, dev panel)
		p.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(p)
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		p.play()
		_loops[id] = p
	p.volume_db = linear_to_db(maxf(0.001, vol * volume_sfx))
	p.pitch_scale = pitch


var music_on := false     # the user asked for no BGM


func music(id: String) -> void:
	if not music_on:
		return
	var s := _stream("music_" + id)
	if s == null or music_player.stream == s:
		return
	if music_player.playing:
		var tw := create_tween()
		tw.tween_property(music_player, "volume_db", -40.0, 1.2)
		await tw.finished
	music_player.stream = s
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	music_player.volume_db = -40.0
	music_player.play()
	create_tween().tween_property(music_player, "volume_db", linear_to_db(volume_music), 2.0)
