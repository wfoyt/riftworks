extends Node
## Procedural audio: every sound effect and the ambient score are synthesized
## at startup, so the game ships with no audio files.

const RATE := 44100

var _sfx := {}
var _players: Array[AudioStreamPlayer] = []
var _music_player: AudioStreamPlayer
var _hum_player: AudioStreamPlayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	apply_volume()
	if not Game.has_cmd("mute"):
		WorkerThreadPool.add_task(_pregen)

const NAMES := ["fire_a", "fire_b", "portal_open", "teleport", "fizzle", "portals_cleared", "pickup", "drop",
	"deny", "jump", "land", "step", "door", "button_on", "button_off", "impact", "dissolve", "spawn",
	"complete", "arrive", "death", "ui_click", "ui_hover", "laser_hit"]
var _mutex := Mutex.new()
var _music_stream: AudioStreamWAV
var _want_music := false

func _pregen() -> void:
	for n in NAMES:
		var s := SynthLib.make(n)
		_mutex.lock()
		if not _sfx.has(n):
			_sfx[n] = s
		_mutex.unlock()
	var m := SynthLib.make_music()
	_mutex.lock()
	_music_stream = m
	_mutex.unlock()

func _process(_d: float) -> void:
	if _want_music and _music_player and not _music_player.playing:
		_mutex.lock()
		var m := _music_stream
		_mutex.unlock()
		if m:
			_music_player.stream = m
			_music_player.play()

func _setup_buses() -> void:
	if AudioServer.get_bus_index("SFX") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "SFX")
		AudioServer.set_bus_send(i, "Master")
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.6
		rv.damping = 0.4
		rv.wet = 0.18
		rv.dry = 1.0
		AudioServer.add_bus_effect(i, rv)
	if AudioServer.get_bus_index("Music") == -1:
		AudioServer.add_bus()
		var j := AudioServer.bus_count - 1
		AudioServer.set_bus_name(j, "Music")
		AudioServer.set_bus_send(j, "Master")

func apply_volume() -> void:
	var v: float = Game.settings.get("volume", 0.8)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))
	var m: float = Game.settings.get("music", 0.45)
	var mi := AudioServer.get_bus_index("Music")
	if mi >= 0:
		AudioServer.set_bus_volume_db(mi, linear_to_db(maxf(m, 0.0001)))

func stream(n: String) -> AudioStream:
	_mutex.lock()
	var have: AudioStream = _sfx.get(n)
	_mutex.unlock()
	if have:
		return have
	var s := SynthLib.make(n)
	_mutex.lock()
	_sfx[n] = s
	_mutex.unlock()
	return s

func play(n: String, vol_db := 0.0) -> void:
	if Game.has_cmd("mute"):
		return
	var s := stream(n)
	if s == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = s
			p.volume_db = vol_db
			p.pitch_scale = randf_range(0.9, 1.1) if n == "step" or n == "impact" else 1.0
			p.play()
			return

func play3d(n: String, pos: Vector3, vol_db := 0.0) -> void:
	if Game.has_cmd("mute"):
		return
	var s := stream(n)
	if s == null:
		return
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = vol_db
	p.bus = "SFX"
	p.unit_size = 6.0
	p.max_distance = 60.0
	p.attenuation_filter_cutoff_hz = 12000.0
	tree.current_scene.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)

func music(on: bool) -> void:
	if Game.has_cmd("mute"):
		return
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.bus = "Music"
		add_child(_music_player)
	_want_music = on
	if not on:
		_music_player.stop()
