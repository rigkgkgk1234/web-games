class_name LevelUp
## 전투 뒤 경험치 · 레벨 업 · 갈래 고르기


static func _stats(id: String, lv: int) -> Array:
	var H: Dictionary = DB.d.heroes[id]
	var l := (lv - 1) * 0.625
	return [roundi(H.hp[0] + H.hp[1] * l), roundi(H.atk[0] + H.atk[1] * l), roundi(H.def[0] + H.def[1] * l)]


static func _gains(id: String, a: int, b: int) -> String:
	var x := _stats(id, a)
	var y := _stats(id, b)
	var out: PackedStringArray = []
	for i in 3:
		if y[i] > x[i]:
			out.append("%s +%d" % [["체력", "공격", "방어"][i], y[i] - x[i]])
	return " · ".join(out)


static func _face(id: String) -> TextureRect:
	var t := TextureRect.new()
	t.texture = DB.portrait(State.look.get(id, id))
	t.custom_minimum_size = Vector2(64, 64)
	return t


static func reward(ui: Ui, title: String, gain: int) -> void:
	if gain == 0 or State.lv >= State.max_lv():
		return
	var at: Array = DB.d.xp_at
	var xp0 := State.xp
	var lv0 := State.lv
	State.gain_xp(gain)
	var box := ui.open(title, false)
	var head := ui.label("파티 레벨 %d" % lv0, 24, DB.AMBER)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.001
	bar.custom_minimum_size.y = 18
	var info := ui.label("", 20, DB.DIM)
	box.add_child(head)
	box.add_child(bar)
	box.add_child(info)
	var rows := _grid(State.party.size())
	box.add_child(rows)
	rows.visible = State.lv > lv0   # 레벨이 오를 전투면 자리를 미리 잡아 둠
	for id: String in State.party:
		rows.add_child(_row(ui, id, DB.d.heroes[id].name + "\n" + _gains(id, lv0, State.lv)))
	rows.modulate.a = 0.0
	var go := {"on": false}
	var cta := ui.button("건너뛰기", func():
		if go.on:
			Audio.sfx("confirm")
			ui.answered.emit(true)
		go.on = true)
	cta.alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(cta)
	ui.focus_first()
	# 차오르는 막대
	var t := -0.35
	var shown := lv0
	var ticks := 0
	var dur := 1.1 + minf(1.2, gain * 0.008) + (State.lv - lv0) * 0.35
	while t < 1:
		await ui.get_tree().process_frame
		t = 1.0 if go.on else minf(1, t + ui.get_process_delta_time() / dur)
		var k := maxf(0, t)
		var e := 4 * k * k * k if k < 0.5 else 1 - pow(-2 * k + 2, 3) / 2
		var x := xp0 + (State.xp - xp0) * e
		while shown < State.lv and (x >= at[shown + 1] or k >= 1):
			shown += 1
			head.text = "파티 레벨 %d — 레벨 업!" % shown
			rows.modulate.a = 1.0
			Audio.sfx("levelUp")
		var top: bool = shown >= State.max_lv()
		bar.value = 1.0 if top else (x - at[shown]) / (at[shown + 1] - at[shown])
		info.text = "경험치 +%d · %s" % [roundi(x - xp0), "최고 레벨" if top else "다음 레벨까지 %d" % ceili(at[shown + 1] - x)]
		if int(e * 20) > ticks:
			ticks = int(e * 20)
			Audio.sfx("xp", 1.0, 1.0 + e * 0.5)
	go.on = true
	var need := State.pending_heroes()
	cta.text = _want(need) if need else "계속"
	await ui.answered
	ui.close()
	await pick_all(ui, need)


# ───── 갈래: 기술 또는 특성 ─────
static func is_trait(k: String) -> bool:
	return DB.d.traits.has(k)


static func info(k: String) -> Dictionary:
	return DB.d.traits[k] if is_trait(k) else DB.d.skills[k]


static func name_of(k: String) -> String:
	return info(k).name


static func _cost(k: String) -> String:
	var S := info(k)
	return "특성" if is_trait(k) else "빛 %d" % S.cost if S.get("cost", 0) else "빛 +%d" % S.gain if S.get("gain", 0) else ""


static func _want(ids: Array) -> String:
	var n := [0, 0]
	for id: String in ids:
		for t in State.pending(id):
			n[1 if is_trait(t[1]) else 0] += 1
	var what := "새 기술 고르기" if n[1] == 0 else "특성 고르기" if n[0] == 0 else "기술 · 특성 고르기"
	return what + (" (%d명)" % ids.size() if ids.size() > 1 else "")


# 어떤 기술을 강하게 하는 특성인데 그 기술을 배우지 않았으면 그 까닭
static func _lock(id: String, k: String) -> String:
	if State.can_pick(id, k):
		return ""
	var needs: Array = DB.d.traits[k].needs
	var tiers: Array = DB.d.tree[id].filter(func(t): return t[1] in needs or t[2] in needs)
	var never: bool = tiers.all(func(t): return State.picks.get(id, {}).has(str(int(t[0]))))
	var nm := DB.josa(" · ".join(needs.map(name_of)), "을", "를")
	return nm + (" 배우지 않아 고를 수 없음" if never else " 배우면 고를 수 있음")


static func pick_all(ui: Ui, ids: Array) -> void:
	for id: String in ids:
		for tier in State.pending(id):
			await _pick(ui, id, tier)


static func _pick(ui: Ui, id: String, tier: Array) -> void:
	var what := "특성" if is_trait(tier[1]) else "기술"
	var opts := []
	var forced := false
	for i in 2:
		var k: String = tier[i + 1]
		var why := _lock(id, k)
		forced = forced or why != ""
		opts.append(["%s 갈래 · %s   %s" % [DB.d.branch[id][i], name_of(k), _cost(k)], k, info(k).desc, why])
	var lead := "%s의 새 %s. " % [DB.d.heroes[id].name, what]
	lead += "배우지 않은 기술의 강화는 고를 수 없어, 이번에는 한쪽으로 정해집니다." if forced else "둘 가운데 하나를 고릅니다. 한 번 고르면 바꿀 수 없습니다."
	opts.append(["기술 · 특성 모두 보기", "tree"])
	var pick := ""
	while true:
		pick = await ui.ask("Lv %d · %s 고르기" % [tier[0], what], [lead], opts, false)
		if pick == "tree":
			await tree(ui, id)
			continue
		if await ui.ask(name_of(pick), [info(pick).desc], [[DB.josa(name_of(pick), "을", "를") + (" 익힌다" if is_trait(pick) else " 배운다"), true], ["다시 고르기", false]], false):
			break
	State.pick(id, int(tier[0]), pick)


# ───── 장이 바뀌며 레벨이 오름 ─────
static func grow(ui: Ui, lv0: int) -> void:
	var box := ui.open("성장", false)
	var head := ui.label("파티 레벨 %d" % State.lv, 24, DB.AMBER)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var sub := ui.label("먼 길을 오며 일행이 단단해졌다", 20, DB.DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var rows := _grid(State.party.size())
	box.add_child(rows)
	for id: String in State.party:
		rows.add_child(_row(ui, id, DB.d.heroes[id].name + "\n" + _gains(id, lv0, State.lv)))
	var need := State.pending_heroes()
	_button(ui, box, _want(need) if need else "계속", true)
	Audio.sfx("levelUp")
	ui.focus_first()
	await ui.answered
	ui.close()
	await pick_all(ui, need)


# ───── 늦게 합류한 동료: 파티 레벨에 맞춰 자라고 놓친 갈래를 고름 ─────
static func join(ui: Ui, ids: Array) -> void:
	var box := ui.open(DB.d.heroes[ids[0]].name + " 합류" if ids.size() == 1 else "일행 합류", false)
	var n := 0
	for id: String in ids:
		var a := _stats(id, 1)
		var b := _stats(id, State.lv)
		n += State.pending(id).size()
		box.add_child(_row(ui, id, "%s · Lv %d\n체력 %d → %d · 공격 %d → %d" % [DB.d.heroes[id].name, State.lv, a[0], b[0], a[1], b[1]]))
	box.add_child(ui.label("그동안 놓친 갈래 %d개를 고를 수 있음. 한 번 고르면 바꿀 수 없음." % n, 20, DB.DIM))
	_button(ui, box, "하나씩 고르기", "one")
	_button(ui, box, "추천대로 고르기", "auto")
	_button(ui, box, "기술 · 특성 모두 보기", "tree")
	Audio.sfx("page")
	ui.focus_first()
	var r: String = await ui.answered
	ui.close()
	if r == "tree":
		await tree(ui, ids[0])
		await join(ui, ids)
		return
	if r == "one":
		await pick_all(ui, ids)
		return
	# 추천: 갈래를 번갈아 (Lv 2 · 3 앞 갈래 → 4 · 5 뒤 갈래 → …, 고를 수 없는 것은 건너뜀)
	for id: String in ids:
		for t in State.pending(id):
			State.pick(id, int(t[0]), t[1] if int((t[0] - 2) / 2) % 2 == 0 else t[2])


# ───── 기술 · 특성 모두 보기 ─────
## 동료마다 배운 것(노란 글씨) · 고를 수 있는 것(흰 글씨) · 아직이거나 놓친 것(어두운 글씨). 누르면 설명
static func tree(ui: Ui, id: String) -> void:
	Audio.sfx("page")
	while id != "":
		var box := ui.open("기술 · 특성")
		var left := "최고 레벨" if State.lv >= State.max_lv() else "다음 레벨까지 %d" % (DB.d.xp_at[State.lv + 1] - State.xp)
		box.add_child(ui.label("파티 레벨 %d · %s" % [State.lv, left], 20, DB.DIM))
		var tabs := HBoxContainer.new()
		box.add_child(tabs)
		for h: String in State.party:
			var b := ui.button(DB.d.heroes[h].name + (" ●" if State.pending(h) else ""), func():
				Audio.sfx("move")
				ui.answered.emit(h), 20)
			b.modulate = DB.AMBER if h == id else Color.WHITE
			tabs.add_child(b)
		var st := _stats(id, State.lv)
		var n := State.pending(id).size()
		var head := HBoxContainer.new()
		head.add_child(_face(id))
		head.add_child(ui.label("%s · 체력 %d · 공격 %d · 방어 %d\n%s · %s 갈래%s" % [DB.d.heroes[id].name, st[0], st[1], st[2], DB.d.branch[id][0], DB.d.branch[id][1], "   고를 것 %d개" % n if n else ""], 20))
		box.add_child(head)
		var about := ui.label("", 20, DB.DIM)
		var P: Dictionary = State.picks.get(id, {})
		_tree_row(ui, box, about, id, "처음부터", BattleCore.skills_of(id, State.chapter, {}, 99, State.skills.get(id, [])), func(_k): return DB.AMBER)
		for t in DB.d.tree[id]:
			var got: String = P.get(str(int(t[0])), "")
			_tree_row(ui, box, about, id, "Lv %d %s" % [t[0], "특성" if is_trait(t[1]) else "기술"], [t[1], t[2]], func(k):
				return DB.AMBER if k == got else DB.TEXT if got == "" and t[0] <= State.lv and State.can_pick(id, k) else Color(DB.DIM, 0.7))
		box.add_child(ui.label(DB.wrap("칸을 누르면 설명이 나옵니다. 고른 갈래는 바꿀 수 없고, 아직 고르지 않은 것은 다음 전투 전에 고릅니다.", 780, 20), 20, DB.DIM))
		box.add_child(about)
		about.hide()
		var r = await ui.answered
		ui.close()
		id = r if r else ""


static func _tree_row(ui: Ui, box: Node, about: Label, id: String, head: String, list: Array, color: Callable) -> void:
	var h := HBoxContainer.new()
	var l := ui.label(head, 20, DB.DIM)
	l.custom_minimum_size.x = 100
	h.add_child(l)
	for k: String in list:
		var col: Color = color.call(k)
		var b := ui.button(name_of(k), func():
			Audio.sfx("move")
			var why := "" if col == DB.AMBER else _lock(id, k)
			about.text = DB.wrap("%s   %s\n%s%s" % [name_of(k), _cost(k), info(k).desc, "\n" + why if why else ""], 780, 20)
			about.visible = about.get_index() != h.get_index() + 1 or not about.visible or about.get_meta("k", "") != k
			about.set_meta("k", k)
			box.move_child(about, -1)
			box.move_child(about, h.get_index() + 1), 20)
		b.theme_type_variation = "SlimButton"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for s in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			b.add_theme_color_override(s, col)
		h.add_child(b)
	box.add_child(h)


# 일행이 많으면 두 줄로 나란히 (단추가 창 밖으로 밀려나지 않게)
static func _grid(n: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2 if n > 3 else 1
	g.add_theme_constant_override("h_separation", 24)
	return g


static func _row(ui: Ui, id: String, s: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_child(_face(id))
	h.add_child(ui.label(s, 24 if State.party.size() <= 3 else 20))
	return h


static func _button(ui: Ui, box: Node, s: String, v: Variant) -> void:
	var b := ui.button(s, func():
		Audio.sfx("confirm")
		ui.answered.emit(v))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(b)
