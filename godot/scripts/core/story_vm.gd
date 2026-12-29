class_name StoryVM
extends RefCounted
## 대본 실행기: 대사 · 선택 · 조건 · 명령을 차례로 실행합니다. 화면에 보이는 일은 host 가 맡습니다.
## host 가 갖춰야 할 것: say(n) note(n) choose(n, opts) toast(kind, id, n) chapter(n) checkpoint() battle_begin(id, n) cmd(n) look_changed(id) party_changed(added)

var story: StoryParser
var host: Object
var stack: Array = []   # [{ b: 블록 id, i: 다음 줄 }]
var gen := 0            # 불러오기 · 타이틀로 가기로 끊으면 올라감 (예전 실행은 더 진행하지 않음)
var halt := ""


func _init(s: StoryParser, h: Object) -> void:
	story = s
	host = h


func cancel() -> void:
	gen += 1


func position() -> Array:
	return stack.duplicate(true)


func jump(label: String) -> void:
	if not story.labels.has(label):
		push_error("없는 라벨: " + label)
		halt = "error"
		return
	stack = [{"b": story.labels[label], "i": 0}]


## 라벨부터, 또는 저장된 자리(pos)부터 실행. 끝난 까닭을 돌려줌 (끊겼으면 "cancelled")
func run(label: String, pos: Array = []) -> String:
	gen += 1
	var g := gen
	halt = ""
	if pos.is_empty():
		jump(label)
	else:
		stack = pos.duplicate(true)
	while not stack.is_empty() and halt == "":
		var f: Dictionary = stack.back()
		var nodes: Array = story.blocks[f.b]
		if f.i >= nodes.size():
			stack.pop_back()
			continue
		f.i += 1
		await _exec(nodes[f.i - 1], g)
		if g != gen:
			return "cancelled"
	return halt if halt != "" else "end"


func _exec(n: Dictionary, g: int) -> void:
	match n.t:
		"say", "nar":
			await host.say(n)
		"note":
			await host.note(n)
		"if":
			for br in n.branches:
				if Cond.check(br.cond, State.val):
					stack.append({"b": br.b, "i": 0})
					break
		"choice":
			var opts := []
			for k in n.opts.size():
				var o: Dictionary = n.opts[k]
				var ok := Cond.check(o.cond, State.val)
				if ok or o.lock != "" and Cond.check(o.vis, State.val):
					opts.append({"k": k, "text": o.text, "lock": o.lock, "def": o.def, "ok": ok})
			if not opts.any(func(o): return o.ok):
				push_warning("선택지가 모두 잠김: " + n.at)
				return
			var k: int = await host.choose(n, opts)
			if g != gen or k < 0:
				return
			apply(n.opts[k].fx)
			stack.append({"b": n.opts[k].b, "i": 0})
		"cmd":
			await _cmd(n, g)


func apply(list: Array) -> void:
	for fx: String in list:
		var eq := fx.find("=")
		var p := maxi(fx.rfind("+"), fx.rfind("-"))
		if eq > 0:
			State.v[fx.left(eq)] = value(fx.substr(eq + 1))
		elif p > 0 and fx.begins_with("item:"):
			_item(fx.substr(5, p - 5), int(fx.substr(p)))
		elif p > 0:
			_change(fx.left(p), fx.substr(p).to_float())
		elif fx.begins_with("!"):
			State.v[fx.substr(1)] = false
		else:
			State.v[fx] = true


## 대본에 적은 값: 숫자 · true/false · 그 밖은 글자 그대로
static func value(s: String) -> Variant:
	return s == "true" if s in ["true", "false"] else s.to_float() if s.is_valid_float() else s


func _item(id: String, n: int) -> void:
	State.item(id, n)
	host.toast("item", id, n)


func _change(id: String, n: float) -> void:
	var before = State.val(id)
	State.add(id, n)
	if DB.d.trust.has(id) and State.val(id) != before:
		host.toast("trust", id, int(n))


func _cmd(n: Dictionary, g: int) -> void:
	var a: PackedStringArray = n.argv
	match n.name:
		"set":
			State.v[a[0]] = value(a[1]) if a.size() > 1 else true
		"add":
			State.add(a[0], a[1].to_float())
		"unset":
			State.v.erase(a[0])
		"rested":
			State.rested += int(a[0])
		"skill":   # 이야기로 얻는 기술
			var L: Array = State.skills.get_or_add(a[0], [])
			if a[1] not in L:
				L.append(a[1])
				if a.size() < 3:   # quiet 를 붙이면 알림 없이
					host.toast("skill", a[1], 1)
		"trust":
			_change(a[0], a[1].to_float())
		"item":
			_item(a[0], int(a[1]) if a.size() > 1 else 1)
		"name":
			if a[0] not in State.names:
				State.names.append(a[0])
				host.toast("name", a[0], 1)
		"party":
			var added := []
			for p in a:
				var id := p.substr(1)
				if p[0] == "+" and id not in State.party:
					State.party.append(id)
					added.append(id)
				elif p[0] == "-":
					State.party.erase(id)
			await host.party_changed(added)
		"log":
			State.logs.append(n.args)
		"look":
			State.look[a[0]] = a[1]
			host.look_changed(a[0])
		"goto":
			jump(a[0])
		"call":
			stack.append({"b": story.labels[a[0]], "i": 0})   # 끝나면 이 자리로 돌아옴
		"chapter":
			State.chapter = int(a[0])
			var lv0 := State.lv
			State.sync_floor()
			await host.chapter(State.chapter, lv0)
		"checkpoint":
			host.checkpoint()
		"battle":
			var res: String = await host.battle_begin(a[0], n)
			if g != gen:
				return
			State.v.last_battle = res
			if res == "win":
				return
			if a.size() > 1 and a[1].begins_with("lose="):
				jump(a[1].substr(5))
			else:
				halt = "gameover"
		"explore", "ending":
			await host.cmd(n)
			halt = n.name
		_:
			await host.cmd(n)
