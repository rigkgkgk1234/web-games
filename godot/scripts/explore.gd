class_name Explore
extends Node
## 탐색: 옆으로 걸으며 사람과 사물을 조사합니다.

const RANGE := 24.0
const KEEP := 10.0   # 이름표가 뜬 뒤에는 이만큼 더 멀어져야 사라짐

var active := false
var near: Hotspot
var goal := NAN      # 눌러서 걸어가는 곳
var goal_spot: Hotspot
var holding := false # 누른 채 끌고 있음
var pad := 0         # 화면 단추 (-1 · 1)
var _mark_x := NAN
var _mark_a := 0.0
var _mark_t := 0.0

@onready var game: Game = owner


func enter(id: String, x: float, face: int) -> void:
	var w := game.world
	w.load_stage(id, x - DB.VIEW.x / 2)
	var P := w.spawn("ian", "ian", x, face)
	P.z_index = 10
	for h in w.stage.hotspots():
		if h.kind == Hotspot.Kind.NPC:
			w.spawn("o:" + h.name, h.look, h.position.x, h.face).z_index = 5
	w.set_cam(x - DB.VIEW.x / 2 + face * 30)
	w.cam_follow = "ian"
	near = null
	goal = NAN
	active = true
	game.ui.get_node("%Place").text = w.stage.place


func x_of(h: Hotspot) -> float:
	var a: Character = game.world.actors.get("o:" + h.name)
	return a.position.x if a else h.position.x


func top_of(h: Hotspot) -> float:
	var a: Character = game.world.actors.get("o:" + h.name)
	return DB.GROUND - (a.top() if a else (40.0 if h.kind == Hotspot.Kind.EXIT else h.height))


func _walkable(x: float) -> float:
	return clampf(x, 12, game.world.stage.width - 12)


## 화면을 누름: 사람 · 사물이면 가서 조사, 아니면 그리로 걸어감
func press(at: Vector2) -> void:
	if not active or game.busy():
		return
	var x := at.x / 2 + game.world.cam_x
	goal_spot = null
	var best := 18.0
	for h in game.world.stage.hotspots():
		var d := absf(x_of(h) - x)
		if d < best:
			best = d
			goal_spot = h
	goal = x_of(goal_spot) if goal_spot else _walkable(x)
	holding = goal_spot == null


func interact(h: Hotspot = near) -> void:
	if not active or h == null or game.busy():
		return
	var P: Character = game.world.actors.ian
	P.walking = false
	goal = NAN
	pad = 0
	P.face = 1 if x_of(h) >= P.position.x else -1
	var a: Character = game.world.actors.get("o:" + h.name)
	if a:
		a.face = 1 if P.position.x >= a.position.x else -1
	Audio.sfx("step" if h.kind == Hotspot.Kind.EXIT else "tick")
	State.v["seen_" + h.name] = true
	game.run_script(h.run)


func _process(dt: float) -> void:
	var tag := game.ui.tag
	if not active:
		tag.hide()
		return
	var P: Character = game.world.actors.ian
	if game.busy():
		tag.hide()
		holding = false
		if is_nan(P.target):
			P.walking = false
		return
	var dir := int(signf(Input.get_axis("move_left", "move_right")))
	if dir == 0:
		dir = pad
	if dir:
		goal = NAN
	elif holding:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			goal = _walkable(game.get_local_mouse_position().x / 2 + game.world.cam_x)
		else:
			holding = false
	if dir == 0 and not is_nan(goal):
		var d := goal - P.position.x
		if absf(d) < (RANGE * 0.6 if goal_spot else 3.0):
			goal = NAN
			if goal_spot:
				near = goal_spot
				interact()
				return
		else:
			dir = int(signf(d))
	P.walking = dir != 0
	if dir:
		P.position.x = _walkable(P.position.x + dir * 72 * dt)
		P.face = dir
		Audio.sfx("step")
	_find_near(P.position.x)
	tag.visible = near != null
	if near:
		tag.text = near.verb() + "  " + near.label
		var y := minf(top_of(near), DB.GROUND - 46)
		tag.reset_size()
		tag.position = Vector2(clampf((x_of(near) - game.world.cam_x) * 2 - tag.size.x / 2, 4, 956 - tag.size.x), y * 2 - tag.size.y - 10).round()


# 한 번 뜬 이름표는 조금 더 멀어질 때까지 두고, 다른 것이 확실히 더 가까울 때만 바꿈
func _find_near(x: float) -> void:
	var best := RANGE
	var found: Hotspot = null
	if near and absf(x_of(near) - x) < RANGE + KEEP:
		found = near
		best = minf(RANGE, absf(x_of(near) - x) - 6)
	for h in game.world.stage.hotspots():
		var d := absf(x_of(h) - x)
		if h != near and d < best:
			best = d
			found = h
	near = found


func draw_marks(m: Marks) -> void:
	if game.busy():
		_mark_a = 0
		return
	var cam := roundf(game.world.cam_x)
	for h in game.world.stage.hotspots():
		var x := roundf(x_of(h) - cam)
		if h.kind == Hotspot.Kind.EXIT:
			for i in 4:
				m.box(x + h.face * i * 2, DB.GROUND - 16 + i, 2, 7 - i * 2, Color(DB.AMBER, 0.5 + sin(m.t * 4) * 0.3))
		elif h.must and not State.v.has("seen_" + h.name):
			var y := top_of(h) - 10 + roundf(sin(m.t * 3 + h.position.x) * 2)
			var c := Color("9ac0ff") if h.kind == Hotspot.Kind.SPOT else DB.AMBER
			m.box(x - 2, y - 1, 5, 7, Color("100c16"))
			m.box(x - 1, y, 3, 3, c)
			m.box(x - 1, y + 4, 3, 1, c)
	# 걸어갈 곳: 바닥의 고리와 통통 튀는 화살표
	if not is_nan(goal):
		if _mark_a <= 0:
			_mark_t = m.t
		_mark_x = goal
		_mark_a = 1
	else:
		_mark_a -= get_process_delta_time() / 0.18
	if _mark_a > 0:
		var x := roundf(_mark_x - cam)
		var y := DB.GROUND + 1
		var p := fmod((m.t - _mark_t) * 1.2, 1)
		_ring(m, x, y, 8 + p * 8, 2 + p * 2, Color(DB.AMBER, 0.6 * (1 - p) * _mark_a))
		_ring(m, x, y + 1, 8, 2, Color(0.06, 0.05, 0.09, 0.8 * _mark_a))
		_ring(m, x, y, 8, 2, Color(1, 0.85, 0.56, _mark_a))
		var by := y - 14 + roundf(sin(m.t * 6) * 1.5)
		for i in 5:
			m.box(x - 4 + i, by + i - 1, 9 - i * 2, 2, Color(0.06, 0.05, 0.09, _mark_a))
		for i in 4:
			m.box(x - 3 + i, by + i, 7 - i * 2, 1, Color(1, 0.85, 0.56, _mark_a))


func _ring(m: Marks, x: float, y: float, rx: float, ry: float, col: Color) -> void:
	var pts: PackedVector2Array = []
	for i in 25:
		pts.append(Vector2(x + 0.5 + cos(i * TAU / 24) * rx, y + 0.5 + sin(i * TAU / 24) * ry))
	m.draw_polyline(pts, col, 1)
