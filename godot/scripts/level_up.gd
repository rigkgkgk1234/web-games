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
	if gain == 0:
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
	var rows := VBoxContainer.new()
	box.add_child(rows)
	for id: String in State.party:
		var h := HBoxContainer.new()
		h.add_child(_face(id))
		var l := ui.label(DB.d.heroes[id].name + "\n" + _gains(id, lv0, State.lv), 24)
		l.name = "Text"
		h.add_child(l)
		rows.add_child(h)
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
		var x := xp0 + gain * e
		while shown < State.lv and x >= at[shown + 1]:
			shown += 1
			head.text = "파티 레벨 %d — 레벨 업!" % shown
			rows.modulate.a = 1.0
			Audio.sfx("levelUp")
		bar.value = (x - at[shown]) / (at[shown + 1] - at[shown])
		info.text = "경험치 +%d · 다음 레벨까지 %d" % [roundi(x - xp0), ceili(at[shown + 1] - x)]
		if int(e * 20) > ticks:
			ticks = int(e * 20)
			Audio.sfx("xp", 1.0, 1.0 + e * 0.5)
	go.on = true
	var need := State.party.filter(func(id): return State.pending(id).size() > 0)
	cta.text = "새 기술 고르기" if need else "계속"
	await ui.answered
	ui.close()
	for id: String in need:
		for tier in State.pending(id):
			await _pick(ui, id, tier)


static func _pick(ui: Ui, id: String, tier: Array) -> void:
	var opts := []
	for i in 2:
		var S: Dictionary = DB.d.skills[tier[i + 1]]
		opts.append(["%s 갈래 · %s   빛 %d" % [DB.d.branch[id][i], S.name, S.cost], tier[i + 1], S.desc])
	var pick := ""
	while true:
		pick = await ui.ask("Lv %d · 기술 고르기" % tier[0], ["%s의 새 기술. 둘 가운데 하나를 고릅니다. 한 번 고르면 바꿀 수 없습니다." % DB.d.heroes[id].name], opts, false)
		var name: String = DB.d.skills[pick].name
		if await ui.ask(name, [DB.d.skills[pick].desc], [[DB.josa(name, "을", "를") + " 배운다", true], ["다시 고르기", false]], false):
			break
	State.pick(id, int(tier[0]), pick)
