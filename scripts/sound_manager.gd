extends Node

# Sound Manager (Mirror's Edge Rooftop Parkour)
#
# Plays the real recordings gathered in res://sfxs/ and keeps the same
# play(sound_name, pitch_scale, volume_db) API the rest of the game already uses,
# so player.gd, collectible.gd, checkpoint.gd, etc. work unchanged.
#
# A few abstract feedback cues that have no recorded asset (checkpoint, victory,
# coin, boost, crumble) are still synthesised so they never go silent.

const POOL_SIZE: int = 16

# Recorded banks. Each entry is scanned at load time:
#   "dirs"        - folders to scan (non-recursively) for .mp3/.wav/.ogg files
#   "include"     - keep only files whose name contains one of these substrings
#   "exclude"     - drop files whose name contains one of these substrings
#   "max_seconds" - trim long multi-effect compilation files to a short hit
#   "volume_db"   - a fixed gain added to every play() call for this sound
# Add or drop files in the folders and they are picked up automatically.
const FILE_BANKS: Dictionary = {
	"step":           {"dirs": ["res://sfxs/Walking"], "include": ["walking_on_stone_or_concrete_ground"], "exclude": ["footsteps_"]},
	"run_step":       {"dirs": ["res://sfxs/Running"], "include": ["on_hard_ground_road_concrete"], "exclude": ["footsteps_"], "volume_db": -2},
	"wallrun_step":   {"dirs": ["res://sfxs/Running"], "include": ["on_hard_ground_road_concrete"], "exclude": ["footsteps_"], "volume_db": -9},
	"jump":           {"dirs": ["res://sfxs/Jumping"]},
	"land_soft":      {"dirs": ["res://sfxs/Landing"], "include": ["zapsplat"]},
	"land_hard":      {"dirs": ["res://sfxs/zapsplat_pack_leather_sneaker_footsteps_mp3"], "include": ["stomp_hard_step"]},
	"roll":           {"dirs": ["res://sfxs/Rolling"], "volume_db": -7},
	"slide":          {"dirs": ["res://sfxs/Sliding"], "volume_db": -10},
	"wall_hit":       {"dirs": ["res://sfxs/Running"], "include": ["on_hard_ground_road_concrete"], "exclude": ["footsteps_"]},
	"springboard":    {"dirs": ["res://sfxs/Jumping"]},
	"grab":           {"dirs": ["res://sfxs/Hand Contact Sound"], "max_seconds": 0.6, "volume_db": 3.0},
	"mantle":         {"dirs": ["res://sfxs/Hand Contact Sound"], "max_seconds": 1.0, "volume_db": 3.0},
	"victory":        {"dirs": ["res://sfxs/Victory"], "volume_db": 2.0},
	"portal_cyan":    {"dirs": ["res://sfxs/Portals/cyan"]},
	"portal_magenta": {"dirs": ["res://sfxs/Portals/magenta"]},
	"portal_invalid": {"dirs": ["res://sfxs/Portals/invalid"]},
	"portal_exit":    {"dirs": ["res://sfxs/Portals/exit"]},
}

var players: Array[AudioStreamPlayer] = []

var _banks: Dictionary = {}         # sound_name -> Array[String] of file paths
var _stream_cache: Dictionary = {}  # path -> AudioStream
var _last_pick: Dictionary = {}     # sound_name -> int (avoid immediate repeats)
var _fallback: Dictionary = {}      # sound_name -> AudioStream (procedural)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	_build_banks()
	_build_fallbacks()

func _build_banks() -> void:
	for sound_name in FILE_BANKS:
		var cfg: Dictionary = FILE_BANKS[sound_name]
		var files: Array[String] = []
		for dir in cfg.get("dirs", []):
			files.append_array(_scan_dir(dir, cfg.get("include", []), cfg.get("exclude", [])))
		if files.is_empty():
			push_warning("SoundManager: no audio files found for '%s'" % sound_name)
		_banks[sound_name] = files

func _scan_dir(dir_path: String, include: Array, exclude: Array) -> Array[String]:
	var out: Array[String] = []
	for file_name in ResourceLoader.list_directory(dir_path):
		if file_name.ends_with("/") or file_name.get_extension().to_lower() not in ["mp3", "wav", "ogg"]:
			continue
		var lower_name := file_name.to_lower()
		var included := include.is_empty()
		for pattern: String in include:
			if lower_name.contains(pattern.to_lower()):
				included = true
				break
		if not included:
			continue
		var excluded := false
		for pattern: String in exclude:
			if lower_name.contains(pattern.to_lower()):
				excluded = true
				break
		if not excluded:
			out.append(dir_path.path_join(file_name))
	out.sort()
	return out

func play(sound_name: String, pitch_scale: float = 1.0, volume_db: float = 0.0) -> void:
	var stream := _pick_stream(sound_name)
	if stream == null:
		return
	var cfg: Dictionary = FILE_BANKS.get(sound_name, {})
	var vol := volume_db + float(cfg.get("volume_db", 0.0))
	var max_seconds := float(cfg.get("max_seconds", 0.0))
	if max_seconds > 0.0:
		_play_trimmed(stream, pitch_scale, vol, max_seconds)
	else:
		var p := _free_player()
		p.stream = stream
		p.pitch_scale = pitch_scale
		p.volume_db = vol
		p.play()

func _pick_stream(sound_name: String) -> AudioStream:
	if _banks.has(sound_name) and not (_banks[sound_name] as Array).is_empty():
		var bank: Array = _banks[sound_name]
		var idx := 0
		if bank.size() > 1:
			idx = randi() % bank.size()
			if idx == int(_last_pick.get(sound_name, -1)):
				idx = (idx + 1) % bank.size()
		_last_pick[sound_name] = idx
		return _load_stream(bank[idx])
	if _fallback.has(sound_name):
		return _fallback[sound_name]
	return null

func _load_stream(path: String) -> AudioStream:
	if _stream_cache.has(path):
		return _stream_cache[path]
	var s := load(path) as AudioStream
	_stream_cache[path] = s
	return s

func _free_player() -> AudioStreamPlayer:
	for p in players:
		if not p.playing:
			return p
	return players[0]

# Plays a short window of a longer file (used for multi-effect compilation SFX).
func _play_trimmed(stream: AudioStream, pitch_scale: float, volume_db: float, max_seconds: float) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch_scale
	p.volume_db = volume_db
	add_child(p)
	p.play()
	var cut := max_seconds / maxf(pitch_scale, 0.01)
	await get_tree().create_timer(cut).timeout
	if is_instance_valid(p):
		p.stop()
		p.queue_free()

# --- Procedural fallback for cues with no recorded asset ---

func _build_fallbacks() -> void:
	_fallback["checkpoint"] = _tone(880.0, 0.35, 0.35, [1320.0])
	_fallback["coin"] = _tone(1180.0, 0.12, 0.4, [1760.0])
	_fallback["boost"] = _tone(220.0, 0.28, 0.45, [330.0, 660.0])
	_fallback["crumble"] = _noise(0.3, 0.45)
	_fallback["victory"] = _victory_tone()

func _build_wav(samples: PackedFloat32Array, rate: int = 22050) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	var idx := 0
	for s in samples:
		var val := int(clampf(s, -1.0, 1.0) * 32767.0)
		if val < 0:
			val += 65536
		data[idx] = val & 0xFF
		data[idx + 1] = (val >> 8) & 0xFF
		idx += 2
	wav.data = data
	return wav

func _tone(freq: float, duration: float, amp: float, overtones: Array = []) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / count
		var v := sin(t * TAU * freq)
		for o in overtones:
			v += sin(t * TAU * float(o)) * 0.4
		samples[i] = v * pow(1.0 - t, 1.5) * amp
	return _build_wav(samples, rate)

func _noise(duration: float, amp: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / count
		samples[i] = (randf() * 2.0 - 1.0) * pow(1.0 - t, 2.0) * amp
	return _build_wav(samples, rate)

func _victory_tone() -> AudioStreamWAV:
	var rate := 22050
	var duration := 0.9
	var count := int(rate * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / count
		var freq := 659.25 if t < 0.25 else (880.0 if t < 0.5 else 1318.51)
		samples[i] = sin(t * TAU * freq) * (1.0 - t * 0.5) * 0.4
	return _build_wav(samples, rate)
