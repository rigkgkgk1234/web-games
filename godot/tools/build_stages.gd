extends SceneTree
## 웹판의 장면 정의(tools/stages.json)로 무대 장면과 인물 그림 묶음(SpriteFrames)을 만듭니다.
##   godot --headless --path godot --script res://tools/build_stages.gd
## 이미 있는 장면은 건드리지 않습니다 (편집 화면에서 고친 것이 지워지지 않게). 새로 만들려면 끝에  -- --force

var force := false


func _initialize() -> void:
	_build.call_deferred()   # 자동 로드(State · DB)가 준비된 뒤에


func _build() -> void:
	force = "--force" in OS.get_cmdline_user_args()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/stages.json"))
	for id in d.chars:
		_frames(id, d.poses)
	for id in d.ghosts:
		_frames(id + "_ghost", d.poses)
	for id in d.mons:
		_mon(id, d.mons[id])
	for id in d.stages:
		_stage(id, d.stages[id])
	quit()


func _save(res: Resource, path: String) -> void:
	if ResourceLoader.exists(path) and not force:
		print("그대로 둠  ", path)
		return
	var e := ResourceSaver.save(res, path)
	print("만듦  " if e == OK else "실패  ", path)


func _region(tex: Texture2D, r: Rect2) -> AtlasTexture:
	var a := AtlasTexture.new()
	a.atlas = tex
	a.region = r
	return a


func _frames(id: String, poses: Array) -> void:
	var tex: Texture2D = load("res://assets/chars/%s.png" % id)
	var f := SpriteFrames.new()
	f.remove_animation("default")
	for i in poses.size():
		var p: String = poses[i]
		var anim := p.left(-1) if p.begins_with("idle") or p.begins_with("walk") else p
		if not f.has_animation(anim):
			f.add_animation(anim)
			f.set_animation_speed(anim, 8.0 if anim == "walk" else 1.6)
		f.add_frame(anim, _region(tex, Rect2(i * 44, 0, 44, 54)))
	_save(f, "res://assets/chars/%s.tres" % id)


func _mon(id: String, s: Dictionary) -> void:
	var f := SpriteFrames.new()
	f.rename_animation("default", "idle")
	for i in 4:
		f.add_frame("idle", _region(load("res://assets/chars/%s.png" % id), Rect2(i * s.w, 0, s.w, s.h)))
	_save(f, "res://assets/chars/%s.tres" % id)


func _add(root: Node, parent: Node, n: Node, name: String) -> Node:
	n.name = name
	parent.add_child(n)
	n.owner = root
	return n


func _lamp(root: Node, parent: Node, l: Dictionary, name: String, off := Vector2.ZERO) -> void:
	var L = load("res://scripts/world/lamp_light.gd").new()
	L.position = Vector2(l.x, l.y) - off
	L.radius = l.r
	L.glow_color = Color(l.col)
	L.flicker = l.fl
	L.id = l.get("id", "")
	_add(root, parent, L, name)


func _stage(id: String, s: Dictionary) -> void:
	var S = load("res://scripts/world/stage.gd").new()
	S.name = id
	S.place = s.def.name
	S.width = int(s.def.width)
	S.dark = s.def.get("dark", 0.0)
	if s.def.has("darkCol"):
		S.night = Color(s.def.darkCol)
	S.filter = s.def.get("filter", "none")
	S.music = "res://assets/audio/music/%s.ogg" % s.def.music
	if s.def.get("amb", "off") != "off":
		S.ambience = "res://assets/audio/amb/%s.ogg" % s.def.amb
	_add(S, S, CanvasModulate.new(), "Dark")
	var layers := _add(S, S, Node2D.new(), "Layers")
	for i in s.layers.size():
		var l: Dictionary = s.layers[i]
		var P := Parallax2D.new()
		P.scroll_scale = Vector2(l.f, 1)
		_add(S, layers, P, "Layer%d" % i)
		var sp := Sprite2D.new()
		sp.texture = load("res://" + l.url)
		sp.centered = false
		sp.set_meta("_edit_lock_", true)   # 편집 화면에서 배경이 잘못 잡히지 않게 잠가 둠
		_add(S, P, sp, "Image")
		for dy in s.dyn:
			if dy.type == "water" and i == s.layers.size() - 1:
				var w: Node2D = load("res://scripts/world/water.gd").new()
				w.width = l.w
				_add(S, P, w, "Water")
	var props := _add(S, S, Node2D.new(), "Props")
	var front := Node2D.new()
	front.z_index = 50
	var spots := Node2D.new()
	_add(S, S, spots, "Hotspots")
	_add(S, S, front, "Front")
	for p in s.props:
		var sp := Sprite2D.new()
		sp.texture = load("res://" + p.url)
		sp.centered = false
		sp.position = Vector2(p.x, p.y)
		sp.set_meta("_edit_group_", true)   # 누르면 등불까지 통째로 잡힘
		_add(S, front if p.front else props, sp, p.name.capitalize().replace(" ", ""))
		for i in p.lights.size():
			_lamp(S, sp, p.lights[i], "Light%d" % (i + 1), sp.position)
	for dy in s.dyn:
		if dy.type == "fog":
			var g: Node2D = load("res://scripts/world/fog.gd").new()
			g.position.y = dy.y
			g.height = dy.h
			g.color = Color(dy.col, dy.a)
			_add(S, S, g, "Fog")
		elif dy.type == "figures":
			_add(S, S, load("res://scripts/world/figures.gd").new(), "Figures")
		elif dy.type == "lampcore":
			var g: Node2D = load("res://scripts/world/lampcore.gd").new()
			g.position = Vector2(dy.x, dy.y)
			_add(S, S, g, "Lampcore")
			S.move_child(g, props.get_index())   # 소품의 빛이 수정 위로 번지게
		elif dy.type == "fire":
			var g: Node2D = load("res://scripts/world/fire.gd").new()
			g.position = Vector2(dy.x, dy.y)
			g.small = dy.get("small", false)
			_add(S, S, g, "Fire")
	for p in s.cond:
		var sp: Sprite2D = load("res://scripts/world/cond_sprite.gd").new()
		sp.texture = load("res://" + p.url)
		sp.centered = false
		sp.position = Vector2(p.x, p.y)
		sp.when = p.when
		_add(S, S, sp, p.name.capitalize().replace(" ", ""))
	for o in s.def.get("objects", []):
		var h = load("res://scripts/world/hotspot.gd").new()
		h.kind = {"npc": 0, "spot": 1, "exit": 2}[o.kind]
		h.position = Vector2(o.x, 200)
		h.label = o.label
		h.run = o.run
		h.look = o.get("look", "")
		h.face = int(o.get("dir", o.get("face", -1)))
		h.height = o.get("h", 36)
		h.must = o.get("must", false)
		h.when = o.get("when", "")
		h.pose = o.get("pose", "")
		h.verb_text = o.get("verb", "")
		_add(S, spots, h, o.id)
	if s.def.get("weather", "") in ["ash", "snow"]:
		_weather(S, s.def.weather == "snow")
	elif s.def.get("weather", "") in ["embers", "light"]:
		_rising(S, s.def.weather == "light")
	var ps := PackedScene.new()
	ps.pack(S)
	_save(ps, "res://scenes/stages/%s.tscn" % id)
	S.free()


# 내리는 재 · 눈
func _weather(S: Node2D, snow: bool) -> void:
	var a := CPUParticles2D.new()
	a.z_index = 60
	a.position = Vector2(S.width / 2.0, 135)
	a.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	a.emission_rect_extents = Vector2(S.width / 2.0 + 20, 145)
	a.amount = int(S.width / 480.0 * (400 if snow else 85))
	a.lifetime = 8 if snow else 14
	a.preprocess = a.lifetime
	a.direction = Vector2(-0.28 if snow else -0.1, 1)
	a.spread = 12
	a.gravity = Vector2.ZERO
	a.initial_velocity_min = 14 if snow else 8
	a.initial_velocity_max = 28 if snow else 18
	a.scale_amount_min = 0.9
	a.scale_amount_max = 2.1 if snow else 1.7
	var g := Gradient.new()
	g.offsets = [0.0, 0.7, 0.71, 1.0]
	if snow:
		g.offsets = [0.0, 0.5, 0.51, 1.0]
		g.colors = [Color("ffffff"), Color("ffffff"), Color("c8d0e0"), Color("c8d0e0")]
	else:
		g.colors = [Color("7a7680"), Color("7a7680"), Color("c8c4c8"), Color("c8c4c8")]
	a.color_initial_ramp = g
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.08, 0.92, 1.0]
	fade.colors = [Color(1, 1, 1, 0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0)]
	a.color_ramp = fade
	_add(S, S, a, "Snow" if snow else "Ash")


# 아래에서 떠오르는 불티 · 빛 가루
func _rising(S: Node2D, light: bool) -> void:
	var a := CPUParticles2D.new()
	a.z_index = 60
	a.position = Vector2(S.width / 2.0, 135)
	a.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	a.emission_rect_extents = Vector2(S.width / 2.0 + 20, 145)
	a.amount = int(S.width / 480.0 * (200 if light else 300))
	a.lifetime = 14
	a.preprocess = a.lifetime
	a.direction = Vector2(0, -1)
	a.spread = 12
	a.gravity = Vector2.ZERO
	a.initial_velocity_min = 6 if light else 8
	a.initial_velocity_max = 14 if light else 20
	var g := Gradient.new()
	g.offsets = [0.0, 0.5, 0.51, 1.0]
	var c := [Color("ffffff"), Color("c8d8ff")] if light else [Color("ffb050"), Color("ff7030")]
	g.colors = [c[0], c[0], c[1], c[1]]
	a.color_initial_ramp = g
	var fade := Gradient.new()
	fade.offsets = [0.0, 0.08, 0.92, 1.0]
	fade.colors = [Color(1, 1, 1, 0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0)]
	a.color_ramp = fade
	_add(S, S, a, "Light" if light else "Embers")
