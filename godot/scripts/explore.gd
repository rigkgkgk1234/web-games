class_name Explore
extends Node
## 탐색: 옆으로 걸으며 사람과 사물을 조사합니다.

const RANGE := 24.0
const KEEP := 10.0   # 이름표가 뜬 뒤에는 이만큼 더 멀어져야 사라짐
const STEP := 1.2

var active := false
var near: Hotspot
var goal := NAN      # 눌러서 걸어가는 곳
var goal_spot: Hotspot
var holding := false # 누른 채 끌고 있음
var hold_x := 0.0    # 누르고 있는 화면 자리
var pad := 0         # 화면 단추 (-1 · 1)
var _trail: Array[float] = []   # 이안이 지나온 자리, STEP 간격 (동료가 뒤따라 걸음)
var _mark_x := NAN
var _mark_a := 0.0
var _mark_t := 0.0

@onready var game: Game = owner


func enter(id: String, x: float, face: int) -> void:
	var w := game.world
	w.load_stage(id, x - DB.VIEW.x / 2)
	x = clampf(x, 0, w.stage.width)
	var P := w.spawn("ian", "ian", x, face)
	P.z_index = 10
	start_trail()
	refresh()
	place_followers(true)
	w.set_cam(x - DB.VIEW.x / 2 + face * 30)
	w.cam_follow = "ian"
	near = null
	goal = NAN
	active = true
	game.ui.get_node("%Place").text = w.stage.place


## 조건에 맞는 사람을 세우고 맞지 않는 사람을 치움. 대본이 옮겨 둔 자리는 기억함
func refresh() -> void:
	var w := game.world
	var here := {}
	for h in w.stage.hotspots():
		if h.kind != Hotspot.Kind.NPC:
			continue
		var id := "o:" + h.name
		here[id] = true
		if w.actors.has(id):
			var a: Character = w.actors[id]
			var x := roundf(a.position.x if is_nan(a.target) else a.target)
			if x != h.position.x:
				State.v["_ox_" + h.name] = x
			else:
				State.v.erase("_ox_" + h.name)
		else:
			var a := w.spawn(id, h.look, State.v.get("_ox_" + h.name, h.position.x), h.face)
			a.z_index = 5
			a.pose = h.pose
	for id: String in w.actors.keys():
		if id.begins_with("o:") and not here.has(id):
			w.remove(id)


# ───── 뒤따르는 동료 ─────
func followers() -> Array:
	var f: String = State.v.get("_followers", "on")
	return State.party.filter(func(id): return id != "ian" and f != "off" and (f == "on" or id in f.split(",")))


func start_trail() -> void:
	var P: Character = game.world.actors.ian
	_trail.clear()
	for i in 120:
		_trail.append(P.position.x - P.face * (120 - i) * 0.5)


## snap: 이안 바로 뒤에 세움
func place_followers(snap: bool) -> void:
	var w := game.world
	if not active and not snap or not w.actors.has("ian") or w.stage.hotspots().is_empty():
		return
	var P: Character = w.actors.ian
	var L := followers()
	for id in State.look.keys() + State.party:
		if id != "ian" and id not in L and w.actors.has(id):
			w.remove(id)
	for i in L.size():
		var a: Character = w.actors.get(L[i])
		if a == null:
			a = w.spawn(L[i], State.look.get(L[i], L[i]), P.position.x, P.face)
		a.z_index = 9 - i
		a.pose = ""
		if snap:
			a.position.x = P.position.x - P.face * (18 + i * 16)
			a.face = P.face


func _follow(dt: float) -> void:
	var x: float = game.world.actors.ian.position.x
	while absf(x - _trail.back()) >= STEP:   # 화면 갱신 속도와 상관없이 같은 간격으로
		_trail.append(_trail.back() + signf(x - _trail.back()) * STEP)
		if _trail.size() > 200:
			_trail.pop_front()
	var L := followers()
	for i in L.size():
		var a: Character = game.world.actors.get(L[i])
		if a == null or not is_nan(a.target):
			continue
		var d := _trail[maxi(0, _trail.size() - 1 - (i + 1) * 34)] - a.position.x
		a.walking = absf(d) > 1.5
		if a.walking:
			a.position.x += signf(d) * minf(absf(d), 72 * 1.1 * dt)
			a.face = int(signf(d))


func x_of(h: Hotspot) -> float:
	var a: Character = game.world.actors.get("o:" + h.name)
	return a.position.x if a else State.v.get("_ox_" + h.name, h.position.x)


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
	hold_x = at.x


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
		for id in followers():
			var a: Character = game.world.actors.get(id)
			if a and is_nan(a.target):
				a.walking = false
		return
	var dir := int(signf(Input.get_axis("move_left", "move_right")))
	if dir == 0:
		dir = pad
	if dir:
		goal = NAN
	elif holding:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			goal = _walkable(hold_x / 2 + game.world.cam_x)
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
	_follow(dt)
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
