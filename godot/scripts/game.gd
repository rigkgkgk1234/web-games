class_name Game
extends Control
## 게임 진행: 대본 실행기의 host, 장면 전환, 저장, 타이틀 · 메뉴

const STORY := ["ch0", "ch1", "ch2", "ch3", "ch4", "ch5", "ending_A", "ending_B", "ending_C", "ending_D1", "ending_D2", "ending_E"]
const TITLES := [["서장", "재가 내리는 밤"], ["1장", "잿빛 숲"], ["2장", "소금 나루"], ["3장", "무너진 수도원"], ["4장", "회색 속의 이름들"], ["5장", "등불의 도시"]]
const TUTORIAL := {
	"explore": ["돌아다니기", "가고 싶은 곳을 누르거나 키보드 ← → (A · D)로 걷습니다.\n\n사람이나 물건 가까이 가면 *대화 · 조사* 이름표가 나타납니다. 이름표를 누르거나 E · Space 로 말을 걸고 살펴봅니다.\n\n표시가 없는 사람과 물건도 많으니 구석구석 다가가 보세요. 무엇을 알아냈는지에 따라 *이야기가 달라집니다.*\n\n땅 위의 깜박이는 화살표는 다른 곳으로 가는 길입니다. *어떤 일은 다시 돌아올 수 없습니다.*"],
	"choice": ["선택", "이 이야기의 선택은 되돌릴 수 없습니다. 누군가는 당신의 선택을 *기억*합니다.\n\n메뉴의 *여정의 기록*에서 동료들의 마음과 지금까지의 선택을 볼 수 있습니다."],
	"timed": ["시간 제한", "어떤 순간에는 망설일 시간이 없습니다. 막대가 다 줄어들면 *망설인 채로* 지나갑니다."],
}

var story := StoryParser.new()
var vm: StoryVM
var running := false
var black := false        # 화면이 가려져 있음 (다음 대사에서 밝아짐)
var on_title := true
var loading := false
var ending := false       # 엔딩 화면 (메뉴 · 저장을 열지 않음)
var resume := {}          # 저장할 지점
var _saved_at := -10000
var _auto_at := 0.0       # 마지막으로 자동 저장한 플레이 시간
var _slot := RegEx.create_from_string("\\{(\\w+)\\}")

@onready var world: World = %World
@onready var ui: Ui = %UI
@onready var explore: Explore = $Explore
@onready var battle: BattleView = $BattleView
@onready var marks: Marks = %Marks


func _ready() -> void:
	get_tree().auto_accept_quit = false
	for f in STORY:
		story.load_file("res://story/%s.txt" % f)
	for e in story.errors:
		push_error("대본 오류 " + e)
	vm = StoryVM.new(story, self)
	ui.tag.pressed.connect(func(): explore.interact())
	for p in [["%PadLeft", -1], ["%PadRight", 1]]:
		var b: Button = ui.get_node(p[0])
		b.button_down.connect(func(): explore.pad = p[1])
		b.button_up.connect(func(): explore.pad = 0)
	ui.get_node("%PadAct").pressed.connect(func(): explore.interact())
	_fit_window()
	to_title()


func _process(dt: float) -> void:
	if not on_title and not get_tree().paused:
		State.playtime += dt
	world.rate = _rate()


func busy() -> bool:
	return running or loading or on_title or battle.active or ui.modal_open()


## 빨리 넘기는 동안에는 기다림과 걷기도 빨라짐
func _rate() -> float:
	return 4.0 if running and not battle.active and (ui.skip or Input.is_key_pressed(KEY_CTRL)) else 1.0


## 창이 열려 있으면 멈추는 기다리기
func wait(sec: float) -> void:
	while sec > 0:
		await get_tree().process_frame
		if not get_tree().paused:
			sec -= get_process_delta_time() * _rate()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		autosave(true)
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		autosave(true)
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if ui.note_box.visible:
			ui.close_note()
		elif ui.modal.visible:
			if ui.get_node("%Close").visible:
				ui.answered.emit(null)
		elif on_title:
			get_tree().quit()
		else:
			open_menu()


# ───── 입력 ─────
func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		Audio.touch(on_title)
	elif e.is_action_pressed("fullscreen"):
		toggle_fullscreen()


func toggle_fullscreen() -> void:
	State.settings.full = not State.settings.full
	State.write()
	_fit_window()


## 창 크기: 도트가 고르게 보이도록 480×270 의 정수배 가운데 모니터에 들어가는 가장 큰 것
func _fit_window() -> void:
	if OS.has_feature("mobile") or OS.has_feature("web") or Engine.is_embedded_in_editor():
		return
	var w := get_window()
	if State.settings.full:
		w.mode = Window.MODE_FULLSCREEN
		return
	w.mode = Window.MODE_WINDOWED
	var area := DisplayServer.screen_get_usable_rect(w.current_screen)
	var k := maxi(2, int(minf(area.size.x * 0.95 / 480, area.size.y * 0.92 / 270)))
	w.size = Vector2i(480, 270) * k
	w.position = area.position + (area.size - w.size) / 2


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and ui.choice.is_empty():
		if ui.waiting:
			ui.advance()
		elif battle.active:
			battle.tap(e.position)
		else:
			explore.press(e.position)
	elif e is InputEventMouseMotion:
		explore.hold_x = e.position.x


func _unhandled_input(e: InputEvent) -> void:
	if get_tree().paused:
		return
	if e.is_action_pressed("menu"):
		if battle.back():
			return
		open_menu()
	elif e.is_action_pressed("act"):
		if ui.waiting:
			ui.advance()
		elif not busy():
			explore.interact()


# ───── 대본 실행 ─────
func run_script(label: String, pos: Array = []) -> void:
	running = true
	ui.get_node("%Pads").hide()
	var why := await vm.run(label, pos)
	if why == "cancelled":
		return
	running = false
	ui.skip = false
	ui._sync()
	ui.hide_dialog()
	if why == "gameover":
		to_title()
	elif why != "ending":
		await _visible()
		if explore.active:
			explore.refresh()
			_hud(true)
			autosave()


## 하던 이야기와 전투를 더 진행하지 않게 끊음 (화면은 그대로 두고, 가린 뒤 _cancel 로 치움)
func _stop() -> void:
	loading = true
	vm.cancel()
	battle.token += 1


func _cancel() -> void:
	vm.cancel()
	battle.cancel()
	running = false
	ui.waiting = false
	ui.typing = false
	ui.choice = {}
	ui.skip = false
	ui._sync()


func _reset_view() -> void:
	ui.toasts_behind(ui.modal)
	explore.active = false
	ui.hide_dialog()
	ui.get_node("%Choices").hide()
	ui.get_node("%Card").hide()
	_hud(false)
	world.clear_actors()


func _hud(on: bool) -> void:
	ui.get_node("%Hud").visible = on
	ui.get_node("%Pads").visible = on and DisplayServer.is_touchscreen_available()
	_counter()


func _counter() -> void:
	var s: String = State.v.get("_counter", "")
	for m in _slot.search_all(s):   # {이름} → 지금 값
		s = s.replace(m.get_string(), str(roundi(float(State.val(m.get_string(1))))))
	ui.get_node("%CounterText").text = s
	ui.get_node("%Counter").visible = s != "" and explore.active and not battle.active


## 화면을 밝히고, 메뉴가 열려 있으면 닫힐 때까지 기다림. 그동안 끊기지 않았으면 true
func _visible() -> bool:
	var g := vm.gen
	if black:
		black = false
		await ui.fade(false, 0.5)
	await ui.settle()
	return g == vm.gen


# ───── 대본 실행기의 host ─────
func say(n: Dictionary) -> void:
	if not await _visible():
		return
	_mark(n)
	if State.playtime - _auto_at > 60:
		autosave()
	await ui.say(n)


func note(n: Dictionary) -> void:
	if not await _visible():
		return
	ui.hide_dialog()
	_mark(n)
	await ui.note(n.title, n.text)


func choose(n: Dictionary, opts: Array) -> int:
	if not await _visible():
		return -1
	_mark(n)
	autosave()
	for o in opts:   # 예전에 골라 본 것은 조금 흐리게
		o.seen = State.read.has("%s/%d" % [n.at, o.k])
	var g := vm.gen
	var k := await ui.choose(n.prompt, opts, n.timed)
	if g == vm.gen:
		State.read["%s/%d" % [n.at, k]] = 1
	return k


func toast(kind: String, id: String, n: int) -> void:
	ui.toast(kind, id, n)


func look_changed(id: String) -> void:
	var a := world.find(id)
	if a:
		a.set_look(State.look[id])


func party_changed(added: Array) -> void:
	explore.place_followers(false)
	if State.pending_heroes(added):
		if await _visible():
			ui.hide_dialog()
			await LevelUp.join(ui, State.pending_heroes(added))


func chapter(n: int, lv0 := State.lv) -> void:
	resume = {"kind": "start", "state": State.snapshot(), "pos": _here(), "at": ""}
	resume.state.lv = lv0   # 다시 불러왔을 때도 이 장에 와서 자란 것을 보여 주고 고르게 함
	State.chapters[str(n)] = point()
	autosave(true)
	ui.hide_dialog()
	_hud(false)
	if not black:
		await ui.fade(true, 0.6)
	black = true
	var g := vm.gen
	await ui.card(TITLES[n][0], TITLES[n][1], 3.4)
	await ui.settle()
	if g == vm.gen and State.lv > lv0:
		await LevelUp.grow(ui, lv0)


func checkpoint() -> void:
	resume = {"kind": "start", "state": State.snapshot(), "pos": vm.position(), "at": ""}
	autosave()


func battle_begin(id: String, n: Dictionary) -> String:
	if not await _visible():
		return "cancelled"
	_mark(n)
	ui.hide_dialog()
	return await battle.run(id)


func cmd(n: Dictionary) -> void:
	var g := vm.gen
	var a: Array[String] = []
	var o := {}
	for x: String in n.argv:
		var k := x.find("=")
		if k > 0:
			o[x.left(k)] = x.substr(k + 1)
		else:
			a.append(x)
	match n.name:
		"scene":
			ui.skip = false
			ui._sync()
			explore.active = false
			_hud(false)
			if not black and o.get("fade", "") != "no":
				ui.hide_dialog()
				await ui.fade(true, 0.5)
				if g != vm.gen:
					return
				black = true
			world.load_stage(a[0], a[1].to_float() if a.size() > 1 else 0.0)
			_stage_sound()
		"explore":
			explore.enter(a[0], a[1].to_float(), int(a[2]))
			_stage_sound()
		"actor":
			if a.size() == 1:   # 이미 서 있는 사람의 등불만 바꿈
				world.find(a[0]).light_r = o.lightR.to_float()
				return
			var c := world.spawn(a[0], o.get("look", State.look.get(a[0], a[0])), a[1].to_float(), int(a[2]), o.get("kind", "char"))
			c.z_index = 5
			c.pose = "" if o.get("pose", "none") == "none" else o.pose
			c.light_on = o.get("light", "") != "off"
			c.light_r = float(o.get("lightR", c.light_r))
			c.modulate.a = 0.0 if o.get("fade", "") == "in" else float(o.get("alpha", 1))
			c.fade = 1.2 if o.get("fade", "") == "in" else 0.0
		"move":
			var c := world.find(a[0])
			if c == null:
				return
			c.pose = ""
			world.walk(c, a[1].to_float(), float(o.get("speed", a[2] if a.size() > 2 else "62")))
			if o.get("wait", "") != "no":
				await _visible()
				if c.walking:
					await c.arrived
		"face":
			var c := world.find(a[0])
			var to := world.find(a[1])
			if c:
				c.face = int(a[1]) if to == null else (1 if to.position.x >= c.position.x else -1)
		"pose":
			var c := world.find(a[0])
			if c:
				c.pose = "" if a[1] == "none" else a[1]
		"hide":
			var c := world.find(a[0])
			if c == null:
				return
			if o.get("fade", "") != "no":
				c.fade = -1.5
				if o.get("wait", "") == "no":   # 저절로 흐려지게 두고 다음으로
					return
				await wait(0.65)
			if g == vm.gen:
				world.remove(c.id)
		"music":
			Audio.music("" if a[0] == "off" else a[0])
		"sfx":
			Audio.sfx(a[0])
		"fade":
			ui.hide_dialog()
			var sec := (a[1].to_float() if a.size() > 1 else 700.0) / 1000 / _rate()
			black = false
			await ui.fade(a[0] == "out", sec)
			if g == vm.gen:
				black = a[0] == "out"
		"dark":
			world.set_dark(world.stage.base_dark if a[0] == "reset" else a[0].to_float())
		"light":   # 등불이름 off · on · dim 0.5
			var L := world.lights.duplicate()
			if a[1] == "on":
				L.erase(a[0])
			else:
				L[a[0]] = 0.0 if a[1] == "off" else a[2].to_float()
			world.set_lights(L)
		"flash":
			ui.flash(Color(a[0] if a else "#ffffff"), a[1].to_float() if a.size() > 1 else 0.8)
		"vfx":
			await _visible()
			var c := world.find(a[1])
			var at: Vector2 = c.position if c else world.last_at.get(a[1], Vector2(world.cam_x + 240, DB.GROUND))
			var col := Color(a[2] if a.size() > 2 else "#fff6d0")
			match a[0]:
				"pillar":
					world.fx.pillar(at.x, col)
				"burst":
					world.fx.burst(at - Vector2(0, 26), col, 24, 50, 30, -20)
				"ring":
					world.fx.ring(at - Vector2(0, 26), col, 30, 0.6)
				"ash":
					world.fx.burst(at - Vector2(0, 26), Color("5a5660"), 30, 50, 20)
		"shake":
			world.shake(a[0].to_float(), a[1].to_float())
		"wait":
			await _visible()
			ui.hide_dialog()
			await wait(a[0].to_float())
		"counter":
			if a[0] == "off":
				State.v.erase("_counter")
			else:
				State.v["_counter"] = n.args
			_counter()
		"tutorial":
			await tutorial(a[0], TUTORIAL[a[0]])
		"followers":   # 탐색할 때 뒤따르는 동료:  (없음) 모두 · off · mira,bran
			State.v["_followers"] = a[0] if a else "on"
			explore.place_followers(true)
		"title":   # 큰 글자 / 작은 글자
			ui.hide_dialog()
			await ui.card(n.args.get_slice(" / ", 0), n.args.get_slice(" / ", 1), 3.0)
		"ending":
			await _show_ending(a[0])
		_:
			push_warning("모르는 명령 @%s (%s)" % [n.name, n.at])


func tutorial(id: String, t: Array) -> void:
	if State.seen.has(id):
		return
	if not await _visible():
		return
	State.seen[id] = 1
	ui.hide_dialog()
	await ui.note(t[0], t[1])


func _stage_sound() -> void:
	Audio.music(world.stage.music)
	Audio.ambience(world.stage.ambience)


# ───── 저장 ─────
func _here() -> Array:
	var p := vm.position()
	p.back().i -= 1
	return p


## 무대의 모습 (전투 뒤 · 이어하기에서 그대로 되돌림)
func view() -> Dictionary:
	var list := []
	for c: Character in world.actors.values():
		if (c.fade > 0 or c.fade == 0 and c.modulate.a > 0) and not c.id.begins_with("b:"):
			list.append({"id": c.id, "look": c.look, "kind": c.kind, "x": c.position.x if is_nan(c.target) else c.target, "face": c.face, "pose": c.pose, "light": c.light_on, "lr": c.light_r, "a": 1.0 if c.fade > 0 else c.modulate.a, "z": c.z_index})
	return {"stage": world.stage_id, "cam": world.cam_x, "actors": list, "music": Audio.music_path, "dark": world.stage.dark, "lights": world.lights, "explore": explore.active}


func set_view(v: Dictionary) -> void:
	world.load_stage(v.stage, v.cam)
	for c in v.actors:
		var a := world.spawn(c.id, c.look, c.x, int(c.face), c.get("kind", "char"))
		a.pose = c.pose
		a.light_on = c.light
		a.light_r = c.get("lr", 70.0)
		a.modulate.a = c.get("a", 1.0)
		a.z_index = int(c.z)
	world.set_dark(v.get("dark", world.stage.base_dark))
	world.set_lights(v.get("lights", {}).duplicate())
	explore.active = v.explore
	if v.explore:
		world.cam_follow = "ian"
		explore.start_trail()
	_stage_sound()
	Audio.music(v.music)


## 지금 줄(대사 · 선택지 · 전투)을 저장할 지점으로 삼음: 상태 + 대본의 자리 + 무대의 모습
func _mark(n: Dictionary) -> void:
	resume = {"kind": "line", "state": State.snapshot(), "pos": _here(), "at": n.at + n.get("text", n.get("args", "")), "view": view()}


## 지금 저장하면 돌아올 지점 (저장할 수 없는 때면 빈 것)
func point() -> Dictionary:
	if on_title or loading:
		return {}
	if explore.active and not running and not battle.active:
		var P: Character = world.actors.ian
		resume = {"kind": "explore", "state": State.snapshot(), "stage": world.stage_id, "x": P.position.x, "face": P.face}
	if resume.is_empty():
		return {}
	return resume.merged({"playtime": State.playtime, "time": Time.get_unix_time_from_system(), "place": world.stage.place}, true).duplicate(true)


func autosave(quiet := false) -> void:
	var p := point()
	if p.is_empty():
		return
	State.auto = p
	_auto_at = State.playtime
	State.write()
	if not quiet and Time.get_ticks_msec() - _saved_at > 6000:
		_saved_at = Time.get_ticks_msec()
		ui.toast_text("자동 저장됨", true)


## 저장한 줄이 지금 대본에서도 같은 줄인지 (대본을 고치면 달라질 수 있음)
func _valid(pos: Array, at: String) -> bool:
	for f in pos:
		if not story.blocks.has(f.b) or f.i >= story.blocks[f.b].size() + 1:
			return false
	var nodes: Array = story.blocks[pos.back().b]
	if pos.back().i >= nodes.size():
		return at == ""
	var n: Dictionary = nodes[pos.back().i]
	return at == "" or at == n.at + n.get("text", n.get("args", ""))


func load_point(d: Dictionary) -> void:
	_stop()
	await ui.fade(true, 0.5)
	_cancel()
	_reset_view()
	ui.title.hide()
	State.restore(d.state)
	State.playtime = d.get("playtime", 0.0)
	_auto_at = State.playtime
	on_title = false
	black = true
	resume = d.duplicate(true)
	loading = false
	if d.kind == "explore":
		explore.enter(d.stage, d.x, int(d.face))
		_stage_sound()
		_hud(true)
		await _visible()
		return
	var pos: Array = d.pos
	for f in pos:
		f.i = int(f.i)
	if not _valid(pos, d.at):
		var b := str(pos[0].b).get_slice("#", 0)   # 대본이 바뀌었으면 그 장면의 처음부터, 장면이 없어졌으면 그 장의 처음부터
		run_script(b if story.labels.has(b) else "ch%d_start" % State.chapter if State.chapter else "start")
		return
	if d.has("view"):
		set_view(d.view)
	run_script("", pos)


# ───── 타이틀 · 메뉴 ─────
func to_title() -> void:
	_stop()
	await ui.fade(true, 0.5)
	_cancel()
	_reset_view()
	on_title = true
	ending = false
	resume = {}
	world.load_stage("title")
	world.spawn("mira", "mira", 300, -1).z_index = 5
	world.spawn("ian", "ian", 272, 1).z_index = 4
	_stage_sound()
	var box := ui.get_node("%TitleMenu")
	ui._clear(box)
	var add := func(t: String, fn: Callable, beside := false):   # beside: 앞 단추와 한 줄에
		var b := ui.button(t, func():
			if loading:
				return
			Audio.sfx("confirm")
			fn.call())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not beside:
			box.add_child(HBoxContainer.new())
		box.get_child(-1).add_child(b)
	if State.auto:
		add.call("이어하기   %s" % DB.fmt_time(State.auto.get("playtime", 0)), func(): load_point(State.auto.duplicate(true)))
	add.call("새로 시작", new_game)
	if State.slots:
		add.call("불러오기", load_menu)
	if State.endings and State.chapters:
		add.call("장 선택", chapter_select, not State.slots.is_empty())
	add.call("엔딩 목록", ending_list)
	ui.get_node("%TitleSub").text = "찾은 엔딩 %d / %d" % [State.endings.size(), DB.d.endings.size()] if State.endings else "등불 시종을 왕도로 데려가는 이야기"
	add.call("설정", settings)
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		add.call("끝내기", func(): get_tree().quit(), true)
	ui.title.show()
	black = false
	await ui.fade(false, 0.7)
	loading = false


func new_game() -> void:
	var r = await ui.ask("난이도", [], [
		["이야기", "story", "전투가 쉬워집니다. 이야기와 선택에 집중하고 싶을 때 알맞습니다."],
		["보통", "normal", "기술과 순서를 생각하며 싸워야 합니다. 권장하는 난이도입니다."],
		["어려움", "hard", "적이 강하고 빛이 부족합니다. 모든 기술을 써야 합니다."],
	])
	if r == null:
		return
	State.settings.diff = r
	begin()


## 엔딩을 하나라도 본 뒤: 지나온 장의 처음으로
func chapter_select() -> void:
	var keys := State.chapters.keys()
	keys.sort()
	var opts := []
	for k in keys:
		var d: Dictionary = State.chapters[k]
		var with := " · ".join(d.state.party.map(func(id): return DB.d.heroes[id].name))
		opts.append(["%s  %s" % TITLES[int(k)], k, "%s — 플레이 %s" % [with, DB.fmt_time(d.get("playtime", 0))]])
	var k = await ui.ask("장 선택", ["그 장을 시작할 때의 선택과 일행을 그대로 이어받습니다. 이어하기도 이 진행으로 바뀝니다."], opts)
	if k != null:
		ui.log_lines.clear()
		load_point(State.chapters[k].duplicate(true))


# ───── 저장 칸 ─────
func _slot_text(d: Dictionary) -> String:
	if d.is_empty():
		return "비어 있음"
	var s := "%s · %s · %s" % [TITLES[int(d.state.chapter)][0], d.get("place", ""), DB.fmt_time(d.get("playtime", 0))]
	if d.has("time"):
		var t := Time.get_datetime_dict_from_unix_time(int(d.time) + int(Time.get_time_zone_from_system().bias) * 60)
		s += "   (%d월 %d일 %02d:%02d)" % [t.month, t.day, t.hour, t.minute]
	return s


## 칸 고르기. 가장 최근에 저장한 칸에 표시. 고른 칸의 이름을 돌려줌 (닫으면 null)
func _slots(head: String, saving: bool) -> Variant:
	var all := {} if saving else {"auto": State.auto if State.auto else {}}
	for i in 5:
		all[str(i + 1)] = State.slots.get(str(i + 1), {})
	var last: float = all.values().map(func(d): return d.get("time", 0.0)).max()
	var opts := []
	for k in all:
		var d: Dictionary = all[k]
		if saving or not d.is_empty():
			var new := "   ◀ 최근" if last > 0 and d.get("time", 0.0) == last else ""
			opts.append([("자동 저장" if k == "auto" else "기록 " + k) + new, k, _slot_text(d)])
	return await ui.ask(head, [] if opts else ["저장한 기록이 없습니다."], opts)


func save_menu() -> void:
	var k = await _slots("저장하기", true)
	if k == null:
		return
	if State.slots.has(k) and not await ui.ask("기록 " + k, ["이 기록을 덮어쓸까요?", _slot_text(State.slots[k])], [["덮어쓰기", true], ["그만두기", false]]):
		save_menu()
		return
	State.slots[k] = point()
	State.write()
	ui.toast_text("저장했습니다")


func load_menu() -> void:
	var k = await _slots("불러오기", false)
	if k != null:
		ui.log_lines.clear()
		load_point((State.auto if k == "auto" else State.slots[k]).duplicate(true))


func begin() -> void:
	loading = true
	await ui.fade(true, 0.7)
	_cancel()
	_reset_view()
	State.reset()
	_auto_at = 0.0
	ui.log_lines.clear()
	ui.title.hide()
	on_title = false
	loading = false
	black = true
	run_script("start")


func open_menu() -> void:
	if on_title or loading or ending or ui.modal_open():
		return
	Audio.sfx("click")
	var r = await ui.ask("메뉴", [], [["이어서 하기", null], ["여정의 기록", "journal"], ["기술 · 특성", "tree"], ["대사 기록", "log"], ["저장하기", "save"], ["불러오기", "load"], ["설정", "set"], ["타이틀로", "title"]])
	match r:
		"journal":
			journal()
		"tree":
			LevelUp.tree(ui, State.party[0])
		"log":
			ui.open_log()
		"save":
			save_menu()
		"load":
			load_menu()
		"set":
			settings()
		"title":
			if await ui.ask("타이틀로", ["타이틀로 돌아갈까요? 지금 진행은 자동 저장되어 이어하기로 계속할 수 있습니다."], [["타이틀로 돌아가기", true]]):
				autosave(true)
				to_title()


func _relation(id: String) -> String:
	var v: float = State.val(id)
	if id == "mira":
		return "이안을 온전히 믿는다. \"오빠\"라고 부르는 일이 잦아졌다." if v >= 8 else "이안에게 마음을 열었다. 두려움을 털어놓기 시작했다." if v >= 6 else "이안을 믿고 싶어 한다. 하지만 아직 조심스럽다." if v >= 4 else "이안이 자신을 짐짝처럼 여긴다고 느낀다." if v >= 2 else "이안에게 마음을 닫았다."
	if id == "serin":
		if State.val("serin_left"):
			return "불의 방에서 끝내 이안의 선택을 등지고 떠났다."
		match State.v.serin_fate:
			"dead":
				return "잿빛 숲에서 이안의 손에 죽었다."
			"released" when "serin" not in State.party and not State.val("serin_joined"):
				return "숲에서 풀려나 사라졌다. 어디선가 지켜보고 있을지도 모른다."
		return "이안 일행을 동료라 부른다. 웃는 얼굴이 늘었다." if v >= 7 else "여전히 날이 서 있지만, 이안 일행과 함께 걷는다." if v >= 4 else "경계를 풀지 않는다. 언제든 칼을 뽑을 수 있다." if v >= 2 else "이안 일행을 원수로 여긴다."
	if State.val("bran_dead"):
		return "이안의 곁에서 마지막까지 싸웠다."
	if State.val("bran_spared"):
		return "탑의 계단에서 이안과 칼을 맞댔다. 그리고 길을 비켰다."
	if str(State.val("bran_state")) == "left":
		return "이안과 다른 길을 택했다. 기사단의 맹세를 지키러 떠났다."
	return "이안을 다시 전우로 여긴다. 등을 맡길 수 있다." if v >= 8 else "팔 년 전의 일을 묻어 두기로 한 듯하다." if v >= 5 else "이안을 지켜보고 있다. 아직 판단을 미뤘다." if v >= 3 else "이안을 탈영병으로만 본다."


func _mood(id: String) -> String:
	if id == "mira" and State.val("mira_weak"):
		return " (지침)"
	if id == "bran":
		return {"wavering": " (흔들림)", "ally": " (동지)"}.get(str(State.val("bran_state")), "")
	return ""


func _journal_into(box: Control) -> void:
	var line := func(s: String, col := DB.TEXT): box.add_child(ui.label(DB.wrap(s, 780, 20), 20, col))
	line.call("동료들", DB.AMBER)
	for id in DB.d.trust:
		if id != "serin" or State.v.has("serin_fate"):   # 세린은 만난 뒤에
			line.call("%s — %s%s" % [DB.d.trust[id], _relation(id), _mood(id)])
	if State.chapter >= 1:
		line.call("코윈 — " + ("소금 나루의 등불이 되었다." if State.val("corwin_dead") else "숲에서 입은 상처가 깊다." if State.val("corwin_wounded") and not State.val("corwin_healed") else "대장을 따르는 젊은 기사. 아직 살아 있다."))
	if State.val("godwin_exposed"):
		line.call("고드윈 — 제비뽑기를 속인 일이 마을에 알려졌다.")
	elif State.val("godwin_owes"):
		line.call("고드윈 — 이안에게 약점을 잡혔다. 기사 휘장을 내주었다.")
	if State.val("kas_ally"):
		line.call("카스 — 이안 일행과 손을 잡았다. 그 계획이 무엇이든 이제 한배를 탔다.")
	elif State.val("kas_hostile"):
		line.call("카스 — 재의 손은 이제 이안 일행을 노린다.")
	if State.val("varek_yield"):
		line.call("바렉 — 딸의 편지를 읽고, 등불의 방 문을 열어 두었다.")
	elif State.val("varek_doubt"):
		line.call("바렉 — 흔들렸지만, 대감시관의 자리를 내려놓지 못했다.")
	if State.val("petro_exposed"):
		line.call("페트로 — 숨겨 둔 잉걸이 드러나 소금 나루 사람들 앞에 무릎을 꿇었다.")
	line.call("\n기술 · 파티 레벨 %d" % State.lv, DB.AMBER)
	for id in State.party:
		line.call("%s — %s" % [DB.d.heroes[id].name, " · ".join(BattleCore.skills_of(id, State.chapter, State.picks, 99, State.skills.get(id, [])).map(LevelUp.name_of) + BattleCore.picks_of(id, State.picks).filter(LevelUp.is_trait).map(LevelUp.name_of))])
	if State.names:
		line.call("\n기억한 이름", DB.AMBER)
		for k in State.names:
			line.call("%s (%s) — %s" % [DB.d.names[k].name, DB.d.names[k].where, DB.d.names[k].text])
	line.call("\n지금까지의 선택", DB.AMBER)
	for l in State.logs:
		line.call("· " + l)
	if State.logs.is_empty():
		line.call("아직 없음", DB.DIM)
	line.call("\n가진 물건", DB.AMBER)
	if State.items.is_empty():
		line.call("없음", DB.DIM)
	for k in State.items:
		line.call("%s ×%d — %s" % [DB.d.items[k].name, State.items[k], DB.d.items[k].desc])


func journal() -> void:
	_journal_into(ui.open("여정의 기록"))
	await ui.answered
	ui.close()


func settings() -> void:
	var box := ui.open("설정")
	var S: Dictionary = State.settings
	var row := func(name: String, c: Control):
		var h := HBoxContainer.new()
		var l := ui.label(name, 20)
		l.custom_minimum_size.x = 200
		h.add_child(l)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.custom_minimum_size.y = 40
		h.add_child(c)
		box.add_child(h)
	for p in [["배경음", "music"], ["효과음", "sfx"], ["목소리", "voice"]]:
		var s := HSlider.new()
		s.max_value = 1
		s.step = 0.05
		s.value = S[p[1]]
		var n := ui.label("", 20, DB.DIM)
		n.custom_minimum_size.x = 64
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var show_n := func(x): n.text = "%d%%" % roundi(x * 100) if x > 0 else "끔"
		show_n.call(s.value)
		s.value_changed.connect(func(x):
			S[p[1]] = x
			show_n.call(x)
			Audio.apply_volume())
		s.drag_ended.connect(func(_c):
			if p[1] == "sfx":
				Audio.sfx("confirm")
			elif p[1] == "voice":
				Audio.voice("mira", false))
		row.call(p[0], s)
		s.get_parent().add_child(n)
	var opts := func(name: String, key: String, list: Array):
		var h := HBoxContainer.new()
		var g := ButtonGroup.new()
		for o in list:
			var b := ui.button(o[0], func():
				Audio.sfx("click")
				S[key] = o[1], 20)
			b.toggle_mode = true
			b.button_group = g
			b.button_pressed = S[key] == o[1]
			h.add_child(b)
		row.call(name, h)
	S.speed = int(S.speed)
	opts.call("글자 빠르기", "speed", [["느림", 0], ["보통", 1], ["빠름", 2], ["바로", 3]])
	opts.call("자동 진행 대기", "wait", [["길게", 2.6], ["보통", 1.6], ["짧게", 0.9]])
	opts.call("빨리 넘기기", "skip_all", [["읽은 대사만", false], ["모든 대사", true]])
	opts.call("전투 난이도", "diff", [["이야기", "story"], ["보통", "normal"], ["어려움", "hard"]])
	opts.call("화면 흔들림", "shake", [["켬", true], ["끔", false]])
	if not OS.has_feature("mobile"):
		row.call("화면", ui.button("전체 화면 바꾸기 (F11)", toggle_fullscreen, 20))
	await ui.answered
	ui.close()
	State.write()


# ───── 엔딩 ─────
func _show_ending(code: String) -> void:
	await ui.settle()
	var E: Dictionary = DB.d.endings[code]
	ending = true
	ui.hide_dialog()
	if not State.endings.has(code):
		State.endings[code] = State.playtime
	for k in State.names:
		State.names_seen[k] = 1
	# 다른 길을 고를 수 있게 이 장의 처음을 이어하기로 남겨 둠
	State.auto = State.chapters.get(str(State.chapter), {}).duplicate(true)
	if State.auto.is_empty():
		State.auto = null
	State.write()
	resume = {}
	Audio.music(E.music)
	if not black:
		await ui.fade(true, 0.9)
	black = true
	await ui.card(E.title, "엔딩 %d / %d\n\n%s" % [E.no, DB.d.endings.size(), E.sub.replace(". ", ".\n")], 6.5)
	var box := ui.open("당신이 걸어온 길", false)
	_journal_into(box)
	box.add_child(ui.label("\n플레이 시간 %s · 잠재운 재그림자 %d · 찾은 엔딩 %d / %d" % [DB.fmt_time(State.playtime), State.rested, State.endings.size(), DB.d.endings.size()], 20, DB.DIM))
	var rest: Array = DB.d.endings.keys().filter(func(k): return not State.endings.has(k))
	if rest:
		box.add_child(ui.label("\n아직 가 보지 않은 길", 20, DB.AMBER))
		for k in rest:
			box.add_child(ui.label(DB.wrap("· " + DB.d.endings[k].hint, 780, 20), 20))
	if State.auto:
		box.add_child(ui.label(DB.wrap("\n타이틀에서 '이어하기'를 누르면 %s의 처음으로, '장 선택'을 누르면 지나온 장으로 돌아갑니다." % TITLES[State.chapter][0], 780, 20), 20, DB.DIM))
	box.add_child(ui.button("타이틀로", func(): ui.answer(true)))
	await ui.answered
	ui.close()
	to_title.call_deferred()


func ending_list() -> void:
	var box := ui.open("엔딩 목록")
	for code in DB.d.endings:
		var E: Dictionary = DB.d.endings[code]
		var got: bool = State.endings.has(code)
		box.add_child(ui.label("%d. %s" % [E.no, E.title if got else "？？？"], 20, DB.AMBER if got else DB.DIM))
		box.add_child(ui.label(DB.wrap(E.sub if got else "단서: " + E.hint, 780, 20) + "\n", 20, DB.TEXT if got else DB.DIM))
	box.add_child(ui.label("지금까지 들은 이름: %d / %d" % [State.names_seen.size(), DB.d.names.size()], 20, DB.DIM))
	await ui.answered
	ui.close()
