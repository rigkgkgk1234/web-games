extends Node
## 자동 로드 `Audio`: 배경음(겹쳐 바꾸기) · 환경음 · 효과음 · 목소리

const GATE := {"step": 200, "hit": 40, "touch": 35}
const TAPPY := ["click", "tick", "move"]   # 화면을 누른 소리와 겹치면 생략

var music_path := ""
var _music: AudioStreamPlayer
var _amb: AudioStreamPlayer
var _players := {}
var _last := {}
var _last_touch := -100000


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	apply_volume()


## 설정 음량 → 버스 크기 (기본값일 때 -3 dB: 한꺼번에 울려도 찢어지지 않게 남겨 두는 여유)
func apply_volume() -> void:
	for p in [["Music", "music"], ["Sfx", "sfx"], ["Voice", "voice"]]:
		var k: float = State.settings[p[1]] / State.DEFAULTS[p[1]]
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(p[0]), linear_to_db(maxf(0.0001, k * k)) - 3.0)


func _swap(old: AudioStreamPlayer, path: String, secs: float) -> AudioStreamPlayer:
	if old:
		var t := create_tween()
		t.tween_property(old, "volume_db", -60.0, secs).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		t.tween_callback(old.queue_free)
	if path == "":
		return null
	var s: AudioStreamOggVorbis = load(path)
	s.loop = true
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = "Music"
	p.volume_db = -30
	add_child(p)
	p.play()
	create_tween().tween_property(p, "volume_db", 0.0, secs).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	return p


## 이름("night")이나 파일 길로 배경음 바꾸기. "" 이면 끔
func music(id: String) -> void:
	var path := id if id == "" or id.begins_with("res://") else "res://assets/audio/music/%s.ogg" % id
	if path == music_path:
		return
	music_path = path
	_music = _swap(_music, path, 1.5)


func ambience(path: String) -> void:
	if _amb and _amb.stream.resource_path == path:
		return
	_amb = _swap(_amb, path, 1.5)


func _play(path: String, bus: String, vol: float, pitch: float) -> void:
	var p: AudioStreamPlayer = _players.get(path)
	if p == null:
		p = AudioStreamPlayer.new()
		p.stream = load(path)
		p.bus = bus
		p.max_polyphony = 4
		add_child(p)
		_players[path] = p
	p.volume_db = linear_to_db(vol)
	p.pitch_scale = pitch
	p.play()


func sfx(id: String, vol := 1.0, pitch := 1.0) -> void:
	var now := Time.get_ticks_msec()
	if id in TAPPY and now - _last_touch < 800:
		return
	if GATE.has(id):
		if now - _last.get(id, -100000) < GATE[id]:
			return
		_last[id] = now
	_play("res://assets/audio/sfx/%s.wav" % id, "Sfx", vol, pitch)


## 화면을 누를 때: 잉걸이 타닥 튀는 소리 (타이틀에서는 딸깍)
func touch(title: bool) -> void:
	if title:
		sfx("click")
	else:
		sfx("touch%d" % randi_range(1, 3), 1.0, randf_range(0.95, 1.05))
	_last_touch = Time.get_ticks_msec()


func voice(id: String, think: bool) -> void:
	_play("res://assets/audio/voice/%s%s.wav" % [id, "_think" if think else ""], "Voice", 1.0, 1.0)
