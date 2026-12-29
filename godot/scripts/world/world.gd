class_name World
extends Node2D
## 480×270 도트 화면: 무대를 깔고, 인물 · 카메라 · 흔들림을 다룹니다.

const CHARACTER := preload("res://scenes/character.tscn")

var stage: Stage
var stage_id := ""
var actors := {}          # id → Character  (탐색 장면의 사람은 "o:" 를 붙임)
var cam_x := 0.0
var cam_follow := ""
var rate := 1.0           # 빨리 넘기기 배율
var lights := {}          # 대본이 끄거나 줄인 등불 { 이름: 밝기 배율 }
var last_at := {}         # 무대에서 사라진 사람이 서 있던 자리
var _shake := 0.0
var _shake_t := 0.0
var _shake_dur := 0.1

@onready var cam: Camera2D = $Camera
@onready var fx: Fx = $Fx


func load_stage(id: String, x := 0.0) -> void:
	clear_actors()
	fx.clear()
	if stage_id != id:
		if stage:
			stage.free()
		stage = load("res://scenes/stages/%s.tscn" % id).instantiate()
		stage_id = id
		$StageRoot.add_child(stage)
	set_dark(stage.base_dark)
	set_lights({})
	$Night/Sepia.visible = stage.filter == "sepia"
	last_at = {}
	cam_follow = ""
	set_cam(x)


func set_cam(x: float) -> void:
	cam_x = clampf(x, 0, maxf(0, stage.width - DB.VIEW.x))
	cam.position = Vector2(roundf(cam_x), 0)


## 무대의 어둠을 잠깐 바꿈 (무대를 새로 깔면 본래대로)
func set_dark(x: float) -> void:
	stage.dark = x
	$Night/Tint.color = Color(stage.night * x, 1)
	for a: Character in actors.values():
		a.lamp.set_dark(x)


## 무대의 등불을 끄거나 줄임 (무대를 새로 깔면 본래대로)
func set_lights(dims: Dictionary) -> void:
	lights = dims
	stage.set_lights(dims)


func spawn(id: String, look: String, x: float, face := 1, kind := "char") -> Character:
	var a: Character = actors.get(id)
	if a == null:
		a = CHARACTER.instantiate()
		a.id = id
		$Actors.add_child(a)
		actors[id] = a
	a.position = Vector2(x, DB.GROUND)
	a.face = face
	a.set_look(look, kind)
	a.lamp.set_dark(stage.dark)
	return a


## 대본에서 부르는 이름으로 찾기
func find(id: String) -> Character:
	return actors.get(id, actors.get("o:" + id))


func remove(id: String) -> void:
	if actors.has(id):
		last_at[id] = actors[id].position
		actors[id].queue_free()
		actors.erase(id)


func clear_actors() -> void:
	for id in actors.keys():
		remove(id)


## 화면 밖에 있던 사람은 화면 끝에서부터 걸어 들어옴
func walk(a: Character, x: float, speed: float) -> void:
	var l := cam_x - 14
	var r := cam_x + DB.VIEW.x + 14
	if x > a.position.x and a.position.x < l and x > l:
		a.position.x = l
	elif x < a.position.x and a.position.x > r and x < r:
		a.position.x = r
	a.walk_to(x, speed)


func shake(mag: float, dur: float) -> void:
	if not State.settings.shake:
		return
	_shake = maxf(_shake, mag) if _shake_t > 0 else mag
	_shake_t = maxf(_shake_t, dur)
	_shake_dur = _shake_t


func _process(dt: float) -> void:
	for a: Character in actors.values():
		a.rate = rate
	if stage and actors.has(cam_follow):
		var a: Character = actors[cam_follow]
		var to := clampf(a.position.x - DB.VIEW.x / 2 + a.face * 30, 0, maxf(0, stage.width - DB.VIEW.x))
		set_cam(cam_x + (to - cam_x) * minf(1, dt * 3))
	if _shake_t > 0:
		_shake_t -= dt
		var m := maxf(1, roundf(_shake * (0.5 + 0.5 * maxf(0, _shake_t) / _shake_dur)))
		cam.offset = Vector2(m if Engine.get_process_frames() % 4 < 2 else -m, roundf(randf_range(-0.6, 0.6) * m))
	else:
		cam.offset = Vector2.ZERO
