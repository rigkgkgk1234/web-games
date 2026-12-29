class_name BattleView
extends Node
## 전투 화면: 무대 연출과 명령 고르기. 규칙은 battle_core.gd 가 맡습니다.

# 서는 자리: 화면 x, 높이 보정
const PSLOTS := [Vector2(206, 3), Vector2(180, -5), Vector2(154, 4), Vector2(128, -4), Vector2(102, 2)]
const ESLOTS := [Vector2(294, 3), Vector2(332, -6), Vector2(370, 4), Vector2(408, -5), Vector2(446, 2)]
const HUGE_X := 384.0
# 적의 체력 막대 아래에 찍는 상태 점
const DOTS := {"poison": "7ad07a", "burn": "ff9040", "stun": "f0e060", "vuln": "ff7a6a", "atkUp": "f0a040", "guard": "8ab0ff", "evade": "c0c0d0"}
# 때리지 않는 의도: 글자와 색
const INTENT := {"aoe": ["전체", "f0a060"], "buff": ["강화", "f0c060"], "def": ["방어", "8ab0ff"], "heal": ["흡수", "9ad07a"], "summon": ["부름", "c0a0e0"]}
const TUT := {
	"basic": ["전투의 기본", "위쪽 줄은 *행동 순서*입니다. 빠른 쪽이 더 자주 움직입니다.\n\n적의 머리 위 표시는 *다음에 할 행동*과 노리는 대상입니다. 빨갛게 깜박이는 칼 표시는 강한 공격이니 대비해야 합니다.\n\n기본 공격은 일행이 함께 쓰는 *빛*을 1 모읍니다. 강한 기술은 빛을 씁니다.\n\n재그림자에게 맞으면 이름 옆의 *재* 칸(○)이 채워집니다. 칸이 모두 차면 *잠식*되어 큰 피해를 입고 한 차례 쉬게 됩니다.\n\n*방어*는 받는 피해를 절반으로 줄이고 빛을 1 모읍니다."],
	"mira": ["함께 싸우기", "미라의 *등불 휘두르기*가 재그림자처럼 재로 된 적에 닿으면, 잠시 뒤 재가 흩뿌려지며 피해가 더 들어갑니다.\n\n*따스한 빛*은 체력을 돌려주고 쌓인 재를 털어냅니다.\n\n이안의 *수호*로 적이 노리는 동료를 대신 막을 수 있습니다.\n\n빛 막대 아래의 *자동* 단추를 누르면 일행이 알아서 싸웁니다. 전투가 어려우면 설정에서 *이야기* 난이도로 바꿀 수 있습니다."],
}

signal picked(cmd: Dictionary)

var active := false
var auto := false
var B: BattleCore
var def := {}
var id := ""
var token := 0            # 불러오기 · 타이틀로 끊으면 올라감 (예전 전투는 더 진행하지 않음)
var cur: BattleCore.Unit  # 지금 차례
var _cmd: BattleCore.Unit # 명령을 고르는 중인 동료
var _menu := true
var _skip := false        # 전투 연습을 건너뜀
var _targets := {}        # 고를 수 있는 대상 Unit → 할 일
var _home := {}
var _slot := {}           # 적이 선 자리 번호
# 화면에 보이는 체력 · 막는 양 · 재 · 쓰러짐. 계산은 행동 하나를 통째로 먼저 끝내므로, 화면은 맞는 장면마다 한 대씩 따라감
var _vis := {}
var _hit_at := {}
var _pend := 0
var _moved: Array[Character] = []
var _asleep: Array[Character] = []   # 싸우지 않고 쉬는 동료
var _doze := 0.0
var _spk := RegEx.create_from_string("^([^@/]+)(?:@([a-z_0-9]+))?(?:/(.+))?$")

@onready var game: Game = owner
@onready var world: World = game.get_node("%World")
@onready var marks: Marks = game.get_node("%Marks")
@onready var ui: Ui = game.get_node("%UI")
@onready var box: Control = ui.get_node("%Battle")
@onready var cmds: VBoxContainer = ui.get_node("%Commands")
@onready var auto_button: Button = ui.get_node("%BattleAuto")
@onready var skip_button: Button = ui.get_node("%BattleSkip")


func _ready() -> void:
	auto_button.pressed.connect(func():
		Audio.sfx("click")
		auto = not auto
		_sync_auto()
		if auto and _cmd:
			_choose(B.auto(_cmd)))
	skip_button.pressed.connect(func():
		Audio.sfx("confirm")
		skip_button.hide()
		_skip = true
		if _cmd:
			_choose({}))


func _sync_auto() -> void:
	auto_button.modulate = DB.AMBER if auto else Color.WHITE


# ───── 들어가고 나오기 ─────
func run(battle_id: String) -> String:
	id = battle_id
	def = DB.d.encounters[id]
	var tok := token
	var before := game.view()
	var tries := 0
	var res := ""
	while true:
		res = await _fight(tries)
		if tok != token:
			return "cancelled"
		if res == "win" or def.get("losable", false):
			break
		if await _game_over(tries) == "retry":
			tries += 1
			continue
		return "gameover"
	await ui.fade(true, 0.4)
	if tok != token:
		return "cancelled"
	game.set_view(before)
	ui.fade(false, 0.4)
	return res


func _game_over(tries: int) -> String:
	Audio.sfx("defeat")
	var S: Dictionary = State.settings
	var lines := ["등불이 꺼져 간다… 하지만 아직 끝이 아니다."]
	if tries < 3:
		lines.append("다시 싸울 때마다 적의 공격이 조금씩 약해집니다.")
	var opts := [["다시 싸우기", "retry"]]
	if S.diff != "story" and not def.has("tutorial"):
		opts.append(["난이도를 낮추고 다시 싸우기", "easy"])
	opts.append(["타이틀로", "title"])
	var r: String = await ui.ask("쓰러졌다", lines, opts, false)
	if r == "easy":
		S.diff = "normal" if S.diff == "hard" else "story"
		State.write()
		r = "retry"
	return r


## 진행 중인 전투를 버림 (결과 · 쓴 물건은 반영하지 않음)
func cancel() -> void:
	token += 1
	_close()


func _close() -> void:
	active = false
	cur = null
	_cmd = null
	_targets = {}
	_asleep.clear()
	marks.texts.clear()
	box.hide()
	ui.toasts_behind(ui.modal)
	msg("")


func _wait(sec: float) -> void:
	await game.wait(sec)


# ───── 전투 한 판 ─────
func _fight(tries: int) -> String:
	var tok := token
	await ui.fade(true, 0.35)
	if tok != token:
		return "cancelled"
	await ui.settle()
	if tok != token:
		return "cancelled"
	ui.hide_dialog()
	game.explore.active = false
	game._hud(false)
	var S := State
	var fighters: Array = def.get("party", S.party)
	if tries == 0:   # 아직 고르지 않은 갈래가 있으면 싸우기 전에 고름
		await LevelUp.pick_all(ui, S.pending_heroes(fighters.filter(func(p): return p in S.party and p not in def.get("bench", []))))
		if tok != token:
			return "cancelled"
	B = BattleCore.new(def, fighters, {
		"diff": S.settings.diff, "items": S.items, "lv": S.lv, "picks": S.picks, "looks": S.look,
		"charm": S.items.has("charm"), "assist": tries, "chapter": S.chapter, "skills": S.skills,
		"names": S.names.size(), "mira_weak": S.val("mira_weak"),
	})
	# 이야기가 벌어지던 그 자리에서 싸움
	if world.stage_id == def.scene:
		var dark := world.stage.dark
		var lights := world.lights
		world.load_stage(def.scene, world.cam_x)
		world.set_lights(lights)
		world.set_dark(minf(dark, 0.62))   # 너무 어두우면 싸우는 모습이 안 보이므로 조금 밝힘
	else:
		world.load_stage(def.scene, float(def.get("cam", 0)))
	_home = {}
	_slot = {}
	_moved = []
	var foes: Array[Character] = []
	var heroes := B.party()
	heroes.sort_custom(func(a, b): return a.row < b.row)
	for i in heroes.size():
		_place(heroes[i], PSLOTS[i], 1, 10)
	_asleep.clear()
	_doze = 0.0
	for p in def.get("bench", []):   # 쉬는 동료는 일행 맨 뒤에서 무릎을 꿇고 잠듦
		if p in S.party:
			var a := world.spawn("bench:" + p, S.look.get(p, p), world.cam_x + PSLOTS[heroes.size() - 1].x - 34 - _asleep.size() * 22)
			a.pose = "kneel"
			a.z_index = 9
			a.light_on = p == "mira"
			_asleep.append(a)
	for u in B.enemies():
		foes.append(_place_enemy(u))
	if tries == 0:
		for a in foes:   # 처음 싸울 때: 오른쪽에서 스며 나오며 다가옴
			a.position.x += 34
			a.modulate.a = 0
	active = true
	cur = null
	_sync_vis()
	_sync_auto()
	_skip = false
	skip_button.visible = def.has("tutorial") and S.seen.has("won_" + id)   # 예전에 이겨 본 전투 연습만
	ui._clear(cmds)
	_render()
	box.show()
	ui.toasts_behind(box)
	Audio.music(def.get("music", "battle"))
	Audio.ambience(world.stage.ambience)
	await ui.fade(false, 0.35)
	if tok != token:
		return "cancelled"
	Audio.sfx("whoosh")
	if tries == 0:
		for a in foes:
			a.fade = 2.4
			_slide(a, a.position.x - 34, 0.45)
			await _wait(0.07)
			if tok != token:
				return "cancelled"
		await _wait(0.6)
		if tok != token:
			return "cancelled"
	if def.has("tutorial"):
		await game.tutorial(def.tutorial, TUT[def.tutorial])
		if tok != token:
			return "cancelled"
	await _play(B.pending_say)
	while B.outcome == "" and not _skip:
		if tok != token:
			return "cancelled"
		var t := B.next_turn()
		var u: BattleCore.Unit = t.u
		await _play(t.ev)
		if tok != token:
			return "cancelled"
		if u == null or t.skip or B.outcome != "" or _skip:
			continue
		cur = u
		_render()
		var ev: Array
		if not u.hero:
			await _wait(0.26)
			if tok != token:
				return "cancelled"
			if _skip:
				break
			ev = B.enemy_act(u)
		else:
			var c: Dictionary
			if auto or u.channel:
				await _wait(0.35 if u.channel else 0.2)
				c = B.auto(u)
			else:
				_cmd = u
				_open_menu()
				c = await picked
			if tok != token:
				return "cancelled"
			if _skip:
				break
			ev = B.hero_act(u, c)
		await _play(ev)
	if tok != token:
		return "cancelled"
	# 결과
	cur = null
	skip_button.hide()
	if _skip:   # 싸우지 않은 셈: 쓴 물건은 그대로 두고 경험치만 받음
		_targets = {}
		_render()
		await LevelUp.reward(ui, "전투 연습을 건너뛰었다", int(DB.d.xp_gain.get(id, 0)))
		if tok != token:
			return "cancelled"
		_close()
		return "win"
	_render()
	var win := B.outcome == "win"
	var losable: bool = def.get("losable", false)
	if win or losable:
		for k in B.used:
			S.item(k, -B.used[k])
		S.rested += B.rested
	var won := "버텨 냈다" if def.has("survive") else "승리"
	if win:
		Audio.sfx("victory")
		msg(won + ("!" if def.has("survive") else ""))
	else:
		msg("…" if losable else "쓰러졌다")
	await _wait(1.3 if win else 1.1)
	if tok != token:
		return "cancelled"
	if win or losable:
		await LevelUp.reward(ui, won if win else "전투 끝", int(DB.d.xp_gain.get(id, 0)))
	if tok != token:
		return "cancelled"
	if win and def.has("tutorial"):
		S.seen["won_" + id] = 1
	_close()
	return "win" if win else "lose"


func _place(u: BattleCore.Unit, slot: Vector2, face: int, z: int) -> Character:
	var a := world.spawn("b:%d" % u.uid, u.look, world.cam_x + slot.x, face, "mon" if u.mon else "char")
	a.position.y += slot.y
	a.z_index = z
	a.light_on = u.id == "mira"
	_home[u] = a.position.x
	return a


# 비어 있는 자리에 세움 (거대한 적이 있으면 앞쪽 자리만)
func _place_enemy(u: BattleCore.Unit) -> Character:
	if u.huge:
		return _place(u, Vector2(HUGE_X, 0), -1, 4)
	var huge := B.enemies().any(func(e): return e.huge)
	var free := range(3 if huge else 5).filter(func(i): return not B.enemies().any(func(e): return e != u and _slot.get(e, -1) == i))
	_slot[u] = free[0] if free else randi() % (3 if huge else 5)
	return _place(u, ESLOTS[_slot[u]] - Vector2(20 + _slot[u] * 8 if huge else 0, 0), -1, 8)


# ───── 명령 고르기 ─────
func _choose(c: Dictionary) -> void:
	if _cmd == null:
		return
	_cmd = null
	_targets = {}
	ui._clear(cmds)
	picked.emit(c)


func _head(s: String) -> void:
	ui._clear(cmds)
	_targets = {}
	var p := PanelContainer.new()
	p.theme_type_variation = "SlimPanel"
	p.add_child(ui.label(s, 20, DB.AMBER))
	cmds.add_child(p)


func _row(parent: Control, left: String, right: String, fn: Callable, ok := true, sound := "click") -> Button:
	var b := ui.button(left, func():
		Audio.sfx(sound)
		fn.call(), 20)
	b.theme_type_variation = "SlimButton"
	b.disabled = not ok
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 36
	if right != "":
		var l := ui.label(right, 20, DB.AMBER if right.begins_with("빛") or right.begins_with("×") else DB.DIM)
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.offset_right = -10
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(l)
	parent.add_child(b)
	return b


func _open_menu() -> void:
	_menu = true
	msg("")
	_head(_cmd.name + "의 차례")
	var g := GridContainer.new()
	g.columns = 2
	cmds.add_child(g)
	for sk: String in _cmd.skills + ["guard"]:
		var S: Dictionary = DB.d.skills[sk]
		var cost := "빛 %d" % S.cost if S.has("cost") else "빛 +%d" % S.gain if S.has("gain") else ""
		_row(g, S.name, cost, func(): _pick_target({"skill": sk}, S.name, S.desc, S.tgt), B.can_use(_cmd, sk))
	if B.consumables():
		_row(g, "물건", "", _open_items)
	ui.focus_first()


func _open_items() -> void:
	_menu = false
	_head("물건 — 무엇을 쓸까?")
	for k: String in B.consumables():
		var it: Dictionary = DB.d.items[k]
		_row(cmds, it.name, "×%d" % B.items[k], func(): _pick_target({"item": k}, it.name, it.desc, it.use))
	_back_row()


func _back_row() -> void:
	_row(cmds, "← 뒤로", "", _open_menu, true, "cancel").set_meta("ok", false)
	ui.focus_first()


func _pick_target(c: Dictionary, name: String, desc: String, tgt: String) -> void:
	_menu = false
	_head(name)
	var p := PanelContainer.new()
	p.theme_type_variation = "SlimPanel"
	p.add_child(ui.label(DB.wrap(desc, 380, 20), 20, DB.DIM))
	cmds.add_child(p)
	var list: Array[BattleCore.Unit] = []
	if tgt == "enemy":
		list = B.targetable()
	elif tgt == "ally":
		var other: bool = DB.d.skills.get(c.get("skill", ""), {}).has("noSelf")
		list = B.party().filter(func(u): return not other or u != _cmd)
	elif tgt == "fallen":
		list = B.fallen()
	# 동료는 두 줄로 나란히 (목록이 길어져 무대의 동료를 가리지 않게)
	var g := GridContainer.new()
	g.columns = 1 if tgt == "enemy" else 2
	cmds.add_child(g)
	for u in list:
		var fn := func():
			c.target = u
			_choose(c)
		_row(g, "%s  %d/%d" % [u.label(), u.hp, u.max_hp], "" if u.hero else _intent_text(u), fn, true, "confirm")
		_targets[u] = fn
	if list.is_empty():
		var fn := func(): _choose(c)
		_row(cmds, "사용", "", fn, true, "confirm")
		# 자신 · 모두에게 쓰는 것도 무대의 그 사람을 눌러 쓸 수 있게
		for u in B.units:
			if not u.dead and (not u.hero and not u.untouchable if tgt in ["allEnemies", "randomEnemies"] else u.hero and (tgt in ["party", "allAllies"] or u == _cmd)):
				_targets[u] = fn
	_back_row()
	_render()


func _intent_text(u: BattleCore.Unit) -> String:
	var A := B.act_of(u)
	var s: String = ("!! " if A.kind == "heavy" else "") + A.name
	return s + " → " + u.intent.target.name if u.intent.target else s


## 취소 단추: 고르던 것을 한 단계 뒤로. 뒤로 갈 것이 있었으면 true
func back() -> bool:
	if not active or _cmd == null or _menu:
		return false
	Audio.sfx("cancel")
	_open_menu()
	return true


## 무대의 적이나 동료를 눌러 고르기 (겹치면 가까운 쪽)
func tap(at: Vector2) -> void:
	if _targets.is_empty() or get_tree().paused:
		return
	var p := at / 2 + Vector2(world.cam_x, 0)
	var best: BattleCore.Unit = null
	var bd := 26.0
	for u in B.units:
		var a := _actor(u)
		if u.dead or p.y < a.position.y - 58 or p.y > a.position.y + 18:
			continue
		var d := absf(a.position.x - p.x)
		if d < bd:
			bd = d
			best = u
	if _targets.has(best):
		Audio.sfx("confirm")
		_targets[best].call()


# ───── 화면 위 표시 ─────
func msg(s: String) -> void:
	ui.get_node("%BattleMsg").visible = s != ""
	ui.get_node("%BattleMsgText").text = s


func _render() -> void:
	ui.get_node("%Light").queue_redraw()
	ui.get_node("%Timeline").queue_redraw()
	ui.get_node("%Party").queue_redraw()
	ui.get_node("%BattleGoal").visible = def.has("survive")
	if def.has("survive"):
		ui.get_node("%BattleGoalText").text = "버티기 %d / %d" % [mini(B.round_no, def.survive), def.survive]


func _sync_vis() -> void:
	_vis = {}
	for u in B.units:
		_vis[u] = {"hp": u.hp, "sh": u.st.get("shield", 0), "ash": u.ash, "dead": u.dead}


func shown(u: BattleCore.Unit) -> Dictionary:
	return _vis[u]


func targeted(u: BattleCore.Unit) -> bool:
	return _targets.has(u)


func _actor(u: BattleCore.Unit) -> Character:
	return world.actors.get("b:%d" % u.uid)


func _head_y(u: BattleCore.Unit) -> float:
	return _actor(u).position.y - (100 if u.huge else 52 if u.big else 26 if u.look == "hound" else 44)


# 잠든 동료의 등불은 숨결처럼 커졌다 작아짐
func _process(dt: float) -> void:
	_doze += dt
	for a in _asleep:
		a.light_r = 70 + sin(_doze * 1.7) * 10


func draw_marks(m: Marks) -> void:
	var cam := roundf(world.cam_x)
	for i in _asleep.size():
		if fmod(_doze - i, 3.6) > 1.2 and fmod(_doze - i, 3.6) < 2.5:
			var x := roundf(_asleep[i].position.x - cam)
			var y := _asleep[i].position.y - _asleep[i].top() + 8
			m.box(x - 6, y - 12, 13, 10, Color("f4ecdc"))
			m.box(x - 1, y - 2, 3, 2, Color("f4ecdc"))
			m.text("z", x + 0.5, y - 4, Color("1a1420"), 12, 0, DB.bold)
	for u in B.units:
		var a := _actor(u)
		var v = _vis.get(u)
		if a == null or v == null or v.dead or a.modulate.a < 0.5:
			continue
		var x := roundf(a.position.x - cam)
		var y := a.position.y
		var bob := roundf(sin(m.t * 5) * 1.6)
		if u.hero:
			var top := y - a.top() - 3
			if cur == u:
				_arrow(m, x, top - 9 + bob, Color("ffb63c"), Color("2a1606"))
			if targeted(u):
				_arrow(m, x, top - (21 if cur == u else 9) + bob, Color("8ad070"), Color("0e2008"))
			continue
		if not u.untouchable:
			var w := 60.0 if u.huge else 34.0 if u.big else 24.0
			var x0 := x - w / 2
			m.box(x0 - 1, y + 3, w + 2, 4, Color("100c16"))
			m.box(x0, y + 4, w, 2, Color("3a1a1e"))
			m.box(x0, y + 4, roundf(w * v.hp / u.max_hp), 2, Color("e0604a") if float(v.hp) / u.max_hp < 0.35 else Color("c04a4a"))
			if v.sh:
				m.box(x0, y + 2, minf(w, roundf(w * v.sh / u.max_hp)), 1, Color("a8c8ff"))
			var px := x0
			for k in DOTS:
				if u.st.get(k):
					m.box(px, y + 8, 3, 3, Color(DOTS[k]))
					px += 4
		var top := maxf(28, y - (DB.d.mons[u.look].foot - (18 if u.huge else 0) if a.mon else 48))
		if B.outcome == "" and not u.intent.is_empty():
			_intent(m, u, x, top, 0.25 if m.covered(a.position.x) else 1.0)
		if targeted(u):
			_arrow(m, x, top - 26 + bob, Color("8ad070"), Color("0e2008"))


func _arrow(m: Marks, x: float, y: float, col: Color, dark: Color) -> void:
	var rows := [3, 3, 3, 9, 7, 5, 3, 1]
	for i in 8:
		var w: int = rows[i]
		m.box(x - (w - 1) / 2.0 - 1, y + i - 1, w + 2, 3, dark)
	for i in 8:
		var w: int = rows[i]
		m.box(x - (w - 1) / 2.0, y + i, w, 1, col)
		m.box(x - (w - 1) / 2.0, y + i, ceilf(w / 2.0) if i < 5 else 0.0, 1, col.lightened(0.55))


func _intent(m: Marks, u: BattleCore.Unit, x: float, y: float, alpha: float) -> void:
	var A := B.act_of(u)
	var strike: bool = A.kind in ["atk", "heavy"]
	var label: String = INTENT.get(A.kind, ["…", ""])[0]
	var col := Color(INTENT.get(A.kind, ["", "a098a8"])[1])
	if strike:
		label = "전체" if A.get("aoe", false) else u.intent.target.name if u.intent.target else ""
		col = Color("f4ecdc")
	if A.kind == "heavy":
		col = Color("ff6a50") if sin(m.t * 8) > -0.3 else Color("c04030")
	col.a = alpha
	var tw := DB.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x / 2
	var iw := 9 if A.kind == "heavy" else 7
	var x0 := roundf(x - (tw + iw + 5) / 2)
	m.box(x0, y - 12, tw + iw + 5, 15, Color(0.05, 0.04, 0.07, 0.82 * alpha))
	var ix := x0 + 2
	var iy := y - 7
	if A.kind == "def":
		m.box(ix, iy, 5, 4, col)
		m.box(ix + 1, iy + 4, 3, 1, col)
		m.box(ix + 2, iy + 5, 1, 1, col)
	elif A.kind == "aoe":
		for i in 3:
			m.box(ix, iy + 1 + i * 2, 5, 1, col)
	elif not strike:
		m.box(ix + 2, iy, 1, 6, col)
		m.box(ix, iy + 2, 5, 1, col)
	else:
		for i in 5:
			m.box(ix + i, iy + 5 - i, 1, 1, col)
		m.box(ix, iy + 4, 2, 2, col)
		if A.kind == "heavy":
			m.box(ix + 6, iy, 1, 4, col)
			m.box(ix + 6, iy + 5, 1, 1, col)
	m.text(label, x0 + iw + 2 + tw / 2, y, col)


# ───── 연출 ─────
func _float(u: BattleCore.Unit, dy: float, s: String, col: String, big := false, dx := 0.0) -> void:
	marks.float_text(Vector2(_actor(u).position.x + dx, _head_y(u) + dy), s, Color(col), big)


func _burst(u: BattleCore.Unit, dy: float, col: String, n: int, sp: float, up := 0.0, g := 60.0) -> void:
	world.fx.burst(Vector2(_actor(u).position.x, _head_y(u) + dy), Color(col), n, sp, up, g)


func _slide(a: Character, x: float, dur: float) -> void:
	var x0 := a.position.x
	var t := 0.0
	while t < dur:
		await get_tree().process_frame
		if not is_instance_valid(a):
			return
		if get_tree().paused:
			continue
		t += get_process_delta_time()
		a.position.x = lerpf(x0, x, 1 - pow(1 - minf(1, t / dur), 2))


func _rest_pose(u: BattleCore.Unit) -> String:
	var s := u.st
	return "kneel" if u.dead or u.yielded else "guard" if s.has("guard") or s.has("wall") or s.has("taunt") else ""


# 재 칸 수 → 얼룩 (1 ~ 2칸은 그대로, 3칸부터 묻기 시작해 다 차기 직전에 가장 많이)
func _set_ash(u: BattleCore.Unit, n: int) -> void:
	var old: int = _vis[u].ash
	_vis[u].ash = n
	var a := _actor(u)
	if a.mon or DB.d.chars[a.look].ash == 0:
		return
	var k := 0 if n <= 2 else 2 if n >= u.ash_max - 1 else 1
	if n > old:   # 머리 위에서 부스러기가 내려앉은 뒤에 묻음
		world.fx.ash_fall(a.position.x, _head_y(u))
		await _wait(0.75)
		if not is_instance_valid(a) or not active or not _vis.has(u) or _vis[u].ash != n:
			return
	a.set_ash(k)


func _play(evs: Array) -> void:
	var tok := token
	_moved = []
	_hit_at = {}
	for i in evs.size():
		var e: Dictionary = evs[i]
		if e.t == "hit" and e.burst:
			_burst_later(e)   # 재 흩뿌림: 앞의 한 대에서 0.25초 뒤. 기다리지 않고 이어 감
			continue
		if e.t == "hit":
			_hit_at[e.u] = Time.get_ticks_msec()
		match e.t:
			"act":
				var tgt: BattleCore.Unit = null
				for x in evs.slice(i + 1):
					if x.t in ["hit", "miss", "rest", "heal", "redirect"]:
						tgt = x.get("u", x.get("from"))
						break
				await _anim_act(e, tgt)
			"redirect":
				var a := _actor(e.to)
				_float(e.to, -8, "수호!", "f0b860")
				Audio.sfx("guard")
				a.position.x = _actor(e.from).position.x + 12
				a.pose = "guard"
				a.busy = true
				if a not in _moved:
					_moved.append(a)
			"hit":
				_anim_hit(e)
				await _wait(0.13 if e.src and not e.src.hero and evs.filter(func(x): return x.t == "hit").size() > 2 else 0.24)
				if tok == token and e.died:
					await _anim_death(e.u)
			_:
				await _show_event(e)
		if tok != token:
			return
		_render()
	while _pend > 0:
		await get_tree().process_frame
	if tok != token:
		return
	_sync_vis()
	await _return_home()
	if tok != token:
		return
	for u in B.units:
		var a := _actor(u)
		if a.mon:
			continue
		if u.hero and not u.dead:   # 숨은 동료는 흐릿하게
			a.modulate.a = 0.55 if u.st.has("hidden") else 1.0
		a.rest_pose = _rest_pose(u)
		if a.hurt_t <= 0:
			a.pose = a.rest_pose
	_render()


func _show_event(e: Dictionary) -> void:
	match e.t:
		"say":
			await _say(e.lines)
		"round":
			if def.has("survive") and e.n <= def.survive:
				msg("%d번째 고비" % e.n)
		"miss":
			_float(e.u, 0, "빗나감", "a8b0c0")
			Audio.sfx("miss")
			await _wait(0.2)
		"rest":
			_vis[e.u].dead = true
			Audio.sfx("light")
			world.fx.pillar(_actor(e.u).position.x, Color("fff6d0"), 1.0)
			_burst(e.u, 20, "fff6d0", 24, 30, 40, -30)
			_float(e.u, -6, "잠들다", "fff6d0", true)
			_actor(e.u).fade = -1.4
			await _wait(0.7)
		"spawn":
			_vis[e.u] = {"hp": e.u.hp, "sh": 0, "ash": 0, "dead": false}
			var a := _place_enemy(e.u)
			a.modulate.a = 0
			a.fade = 2.5
			_burst(e.u, 24, "4a4650", 20, 40, 20)
			Audio.sfx("whoosh")
			await _wait(0.3)
		"revive":
			var a := _actor(e.u)
			_vis[e.u].dead = false
			a.modulate.a = 1
			a.rest_pose = ""
			a.pose = ""
			a.hurt_t = 0
			world.fx.pillar(a.position.x, Color("fff6d0"), 0.7)
			_float(e.u, -8, "일어섰다", "fff6d0")
			Audio.sfx("light", 0.8)
			await _wait(0.32)
		"shield":
			_vis[e.u].sh = e.sh
			world.fx.ring(Vector2(_actor(e.u).position.x, _head_y(e.u) + 24), Color("a8c8ff"))
		"call":
			world.fx.pillar(_actor(e.u).position.x)
			_float(e.u, -6, "이름을 부른다", "fff6d0")
			Audio.sfx("light")
			await _wait(0.5)
		"protectFail":
			msg("미라가 쓰러졌다…")
		"heal":
			_vis[e.u].hp = e.hp
			if e.n > 0:
				_float(e.u, 0, "+%d" % e.n, "9ad07a")
				_burst(e.u, 20, "c8f0a0", 10, 30, 20, -10)
				Audio.sfx("heal")
				await _wait(0.22)
		"ash":
			_float(e.u, 10, "재 %d" % e.n, "b8b4c0", false, 10)
			_set_ash(e.u, e.n)
		"consume":
			_float(e.u, -8, "잠식!", "e8e4f0", true)
			_burst(e.u, 20, "6a6670", 24, 50, 30)
			_burst(e.u, 24, "a4a0aa", 16, 45, 20)
			_set_ash(e.u, 0)
			ui.flash(Color("2a2830"), 0.5)
			world.shake(4, 0.3)
			Audio.sfx("ash")
			await _wait(0.38)
		"cleanse":
			_burst(e.u, 18, "ffffff", 10, 30, 25, -20)
			_set_ash(e.u, e.n)
		"light":
			if e.n > 0:
				ui.get_node("%Light").gained(e.n)
				Audio.sfx("light" if e.n >= 2 else "lightUp", 0.6 if e.n >= 2 else 1.0)
		"status":
			var col := "a8c8ff" if e.u.hero else "f0c060"
			var L: Array[BattleCore.Unit] = [e.u]
			if e.all:   # 무리 모두에게: 글씨는 한가운데 위에 한 번, 각자에게는 빛 고리
				L = B.party() if e.u.hero else B.enemies()
				var x0 := INF
				var x1 := -INF
				var y := INF
				for u in L:
					x0 = minf(x0, _actor(u).position.x)
					x1 = maxf(x1, _actor(u).position.x)
					y = minf(y, _head_y(u))
					world.fx.ring(Vector2(_actor(u).position.x, _head_y(u) + 24), Color(col))
				marks.float_text(Vector2((x0 + x1) / 2, y - 6), e.text, Color(col))
			else:
				_float(e.u, 0, e.text, col)
			for u in L:
				_vis[u].sh = maxi(_vis[u].sh, u.st.get("shield", 0))
			Audio.sfx("guard", 0.7)
			await _wait(0.26)
		"delay":
			_float(e.u, -10, "늦춤", "f0e060")
		"stunned":
			_float(e.u, 0, "기절", "f0e060")
			Audio.sfx("stun")
			await _wait(0.45)
		"yield":
			msg(DB.josa(e.u.name, "이", "가") + " 무릎을 꿇었다")
			var a := _actor(e.u)
			if not a.mon:
				a.pose = "kneel"
				a.rest_pose = "kneel"
				a.hurt_t = 0


func _say(lines: Array) -> void:
	var tok := token
	ui.get_node("%Party").hide()
	for l in lines:
		var m := _spk.search(l[0])   # 이름@모습/표정
		var who := m.get_string(1)
		# 이 전투에 없는 동료의 대사는 건너뜀 (적으로 나와 있으면 그대로 말함)
		var hero: String = DB.d.speakers.get(who, "")
		if DB.d.heroes.has(hero) and not B.units.any(func(u): return (u.id if u.hero else u.look) == hero):
			continue
		await ui.say({"who": who, "look": m.get_string(2), "expr": m.get_string(3), "text": l[1], "at": "%s:%s" % [id, l[1]]})
		if tok != token:
			break
	ui.hide_dialog()
	ui.get_node("%Party").show()


func _anim_act(e: Dictionary, tgt: BattleCore.Unit) -> void:
	var u: BattleCore.Unit = e.u
	var a := _actor(u)
	var tok := token
	msg("%s — %s" % [u.label(), e.name])
	a.busy = true
	_moved.append(a)
	if not u.hero:
		if e.kind == "aoe":
			a.flash_t = 0.15
			if not a.mon:
				a.pose = "cast"
			world.shake(3, 0.35)
			Audio.sfx("boom", 0.7)
			for p in B.units:
				if p.hero and not _vis[p].dead:
					_burst(p, 24, "6a6670", 10, 40, 30)
			await _wait(0.25)
			return
		if e.kind not in ["atk", "heavy"]:
			if not a.mon:
				a.pose = "cast"
			a.flash_t = 0.12
			await _wait(0.22)
			return
		if e.kind == "heavy":
			a.flash_t = 0.15
			world.shake(2, 0.2)
			await _wait(0.2)
			if tok != token:
				return
		if not a.mon:
			a.pose = "walk1"
		var x := a.position.x - (16 if u.huge else 24)
		if tgt and not e.aoe and not u.huge:
			x = minf(a.position.x, _actor(tgt).position.x + (34 if u.big else 24))
		await _slide(a, x, 0.18)
		if tok != token:
			return
		if not a.mon:
			a.pose = "atk1"
		Audio.sfx("slash", 0.8)
	elif e.anim == "item":
		a.pose = "cast"
		Audio.sfx("item")
		await _wait(0.25)
	elif e.anim in ["cast", "guard"] or e.tgt in ["ally", "self", "allAllies"]:
		a.pose = "guard" if e.anim == "guard" else "cast"
		Audio.sfx("guard" if e.anim == "guard" else "light", 0.7)
		world.fx.ring(a.position - Vector2(0, 22), Color("a8c8ff") if e.anim == "guard" else Color("fff6d0"))
		if e.tgt == "allEnemies":
			for t in B.units:
				if not t.hero and not _vis.get(t, {"dead": true}).dead:
					world.fx.pillar(_actor(t).position.x, Color("fff0c0"), 0.6)
		await _wait(0.32)
	else:
		# 대상 앞으로 달려가 침
		var all: bool = e.anim == "sweep" or e.tgt == "allEnemies"
		var x := INF
		for t in B.units:
			if not t.hero and _vis.has(t) and not _vis[t].dead and (t == tgt or all):
				x = minf(x, _actor(t).position.x - (30 if all or t.big else 60 if t.huge else 22))
		if x == INF:
			x = a.position.x + 60
		a.pose = "walk1"
		Audio.sfx("move", 0.5)
		await _slide(a, maxf(a.position.x, x), 0.2)
		if tok != token:
			return
		a.pose = "atk0"
		if e.anim == "lamp":
			Audio.sfx("lampFire")
		await _wait(0.07)
		if tok != token:
			return
		a.pose = "atk1"
		if e.anim != "lamp":
			Audio.sfx("slash")


func _anim_hit(e: Dictionary) -> void:
	var u: BattleCore.Unit = e.u
	var a := _actor(u)
	if e.immune:
		_float(u, 0, "무효", "a098a8")
		return
	_vis[u].hp = e.hp
	_vis[u].sh = e.sh
	var quiet: bool = e.poison or e.burn or e.ash   # 독 · 불 · 재로 줄어드는 피해
	a.flash_t = 0.12
	if not a.mon:
		a.pose = "hurt"
		a.hurt_t = 0.3
	if not quiet:
		world.fx.slash(Vector2(a.position.x, _head_y(u) + 18), Color("ffb0a0") if u.hero else Color.WHITE, -1 if u.hero else 1)
	if u.shade and not e.poison:
		_burst(u, 16, "5a5660", 8, 40, 10)
	if e.saved:
		_float(u, -12, "마지막 방패!", "f0b860")
	var col := "7ad07a" if e.poison else "ff9040" if e.burn else "c8c4d0" if e.ash else "ff8a7a" if u.hero else "ffe070" if e.crit else "ffffff"
	_float(u, 0, _dmg(e) + ("!" if e.crit else ""), col, e.crit, randf_range(-4, 4))
	Audio.sfx("crit" if e.crit else "hit", 0.5 if e.poison else 1.0)
	if e.crit or e.dmg > u.max_hp * 0.25:
		world.shake(3, 0.22)
	elif not quiet:
		world.shake(2, 0.16)


# 막은 것이 있으면 함께 적음
func _dmg(e: Dictionary) -> String:
	if e.absorbed == 0:
		return str(e.dmg)
	return "%d (막음 %d)" % [e.dmg, e.absorbed] if e.dmg else "막음 %d" % e.absorbed


# 빛에 닿은 재가 흩뿌려지며 피해가 한 번 더 들어감
func _burst_later(e: Dictionary) -> void:
	_pend += 1
	var tok := token
	await _wait(maxf(0, (_hit_at[e.u] + 250 - Time.get_ticks_msec()) / 1000.0))
	if tok == token:
		var at := Vector2(_actor(e.u).position.x, _head_y(e.u) + 18)
		_vis[e.u].hp = e.hp
		_vis[e.u].sh = e.sh
		world.fx.scatter_ash(at)
		marks.float_text(at + Vector2(16, -8), _dmg(e), Color("fff0c8"), true)
		Audio.sfx("ashBurst")
		if e.died:
			await _wait(0.2)
			if tok == token:
				await _anim_death(e.u)
	_pend -= 1


func _anim_death(u: BattleCore.Unit) -> void:
	var a := _actor(u)
	_vis[u].hp = 0
	_vis[u].sh = 0
	_vis[u].dead = true
	Audio.sfx("death")
	if u.hero:
		_set_ash(u, 0)
		a.pose = "kneel"
		a.rest_pose = "kneel"
		a.hurt_t = 0
		a.modulate.a = 0.6
		_float(u, -8, "쓰러짐", "ff8a7a")
		await _wait(0.3)
	elif u.boss and not a.mon:   # 사람 우두머리는 사라지지 않고 무릎을 꿇음
		a.pose = "kneel"
		a.rest_pose = "kneel"
		a.hurt_t = 0
		_burst(u, 30, "8a7a6a", 14, 40, 20)
		await _wait(0.32)
	else:
		a.fade = -2.2
		_burst(u, 20, "4a4650" if u.shade else "8a3a3a", 50 if u.huge else 22, 60, 30)
		await _wait(0.26)


func _return_home() -> void:
	var back := _moved
	_moved = []
	var far := false
	for a in back:
		a.busy = false
		var u: BattleCore.Unit = B.units[a.id.substr(2).to_int()]
		if absf(a.position.x - _home[u]) > 1:
			_slide(a, _home[u], 0.22)
			far = true
		if a.rest_pose != "kneel" and a.hurt_t <= 0:
			a.pose = _rest_pose(u)
	if far:
		await _wait(0.24)
