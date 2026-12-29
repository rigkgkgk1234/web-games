class_name Ui
extends Control
## 글자와 단추: 대화창 · 선택지 · 알림 · 창 · 타이틀. 자리와 크기는 scenes/main.tscn 에서 고칩니다.

signal advanced
signal chosen(k: int)
signal note_closed
signal answered(value: Variant)

const SPEEDS := [28.0, 50.0, 90.0, 9999.0]
const MUTE := ".,!?…~-—()'\"‘’“”「」『』 \n"

var auto := false
var skip := false
var log_lines: Array = []     # 지나간 대사 [[이름, 글]]
var typing := false
var waiting := false
var choice := {}              # 지금 떠 있는 선택지 { opts, timed, left }
var _n := 0.0
var _pause := 0.0
var _wait_t := 0.0
var _plain := ""
var _voice := ""
var _voice_gap := 0.07
var _voice_t := 0.0
var _think := false
var _read_line := false
var _note_at := 0
var _age := 0.0       # 창이 열리고 지난 시간
var _fade_id := 0
var _card_id := 0

@onready var game: Game = owner
@onready var dialog: Control = %Dialog
@onready var text: RichTextLabel = %Text
@onready var modal: Control = %Modal
@onready var note_box: Control = %Note
@onready var title: Control = %Title
@onready var fade_rect: ColorRect = %Fade
@onready var tag: Button = %Tag


func _ready() -> void:
	%Auto.pressed.connect(func():
		Audio.sfx("click")
		auto = not auto
		skip = false
		_sync())
	%Skip.pressed.connect(func():
		Audio.sfx("click")
		auto = false
		if not skip and waiting and not _read_line and not State.settings.skip_all:
			toast_text("처음 보는 대사는 빨리 넘길 수 없음")
		else:
			skip = not skip
		_sync())
	%Log.pressed.connect(open_log)
	%DialogMenu.pressed.connect(func(): game.open_menu())
	%MenuButton.pressed.connect(func(): game.open_menu())
	%BattleMenu.pressed.connect(func(): game.open_menu())
	%Close.pressed.connect(func():
		Audio.sfx("cancel")
		answered.emit(null))
	%Note.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			close_note())
	for x in [dialog, %Choices, modal, note_box, title, tag, %Hud, %Pads, %Card, %Counter, %Battle]:
		x.hide()
	_sync()


func _sync() -> void:
	%Auto.modulate = DB.AMBER if auto else Color.WHITE
	%Skip.modulate = DB.AMBER if skip else Color.WHITE


func button(label: String, fn: Callable, size := 24) -> Button:
	var b := Button.new()
	b.text = label
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_font(b, size)
	b.pressed.connect(func():
		if b.is_visible_in_tree():   # 누르고 있는 동안 창이 닫히면 눌린 것으로 치지 않음
			fn.call())
	return b


func label(s: String, size := 24, col := DB.TEXT) -> Label:
	var l := Label.new()
	l.text = s
	_font(l, size)
	l.add_theme_color_override("font_color", col)
	return l


func _font(c: Control, size: int) -> void:
	c.add_theme_font_override("font", DB.font_of(size))
	c.add_theme_font_size_override("font_size", size)


# ───── 대화 ─────
func hide_dialog() -> void:
	dialog.hide()


func say(n: Dictionary) -> void:
	var who: String = n.get("who", "")
	var look: String = n.get("look", "")
	if look == "":
		look = DB.d.speakers.get(who, "")
	look = State.look.get(look, look)
	_think = n.get("expr", "") == "생각"
	dialog.show()
	%Portrait.visible = look != ""
	%Name.visible = who != ""
	%NameText.text = who
	%Name.reset_size()
	%Box.offset_left = 152 if look != "" else 18
	if look != "":
		%Face.texture = DB.portrait(look, DB.d.expr.get(n.get("expr", ""), "neutral"))
		%Face.modulate = Color(0.75, 0.78, 0.9) if _think else Color.WHITE
	var s: String = "(" + n.text + ")" if _think else n.text
	log_lines.append([who, s])
	if log_lines.size() > 200:
		log_lines.pop_front()
	_read_line = State.read.has(n.at)
	State.read[n.at] = 1
	if skip and not _read_line and not State.settings.skip_all:
		skip = false
		_sync()
	var lines := DB.wrap(s, 942 - %Box.offset_left - 36, 24, true)
	text.text = DB.bb(lines)
	text.add_theme_color_override("default_color", DB.DIM.lightened(0.35) if who == "" or _think else DB.TEXT)
	_plain = lines.replace("*", "")
	_voice = "mira" if look == "mira0" else look
	_voice_gap = DB.d.voices[_voice].gap if _voice != "" else 0.0
	_voice_t = 9
	_n = 0
	_pause = 0
	_wait_t = 0
	text.visible_characters = 0
	typing = true
	waiting = true
	%Next.hide()
	await advanced


func finish_typing() -> void:
	typing = false
	text.visible_characters = -1
	%Next.show()


func advance() -> void:
	if typing:
		finish_typing()
	elif waiting:
		waiting = false
		if not skip:
			Audio.sfx("tick")
		advanced.emit()


func _process(dt: float) -> void:
	_age += dt
	if modal.visible:   # 내용에 맞는 높이. 길면 안에서 굴림
		%ModalScroll.custom_minimum_size.y = minf(450, %ModalBody.get_combined_minimum_size().y)
	if get_tree().paused:
		return
	var fast: bool = waiting and (skip and (_read_line or State.settings.skip_all) or Input.is_key_pressed(KEY_CTRL))
	if typing:
		if fast or SPEEDS[State.settings.speed] > 1000:
			finish_typing()
		else:
			_type(dt)
	elif waiting:
		_wait_t += dt
		if fast and _wait_t > 0.12 or auto and _wait_t > State.settings.wait + _plain.length() * 0.035:
			advance()
	if not choice.is_empty() and choice.timed > 0:
		choice.left -= dt
		%TimerBar.value = choice.left / choice.timed * 100
		if choice.left <= 0:
			var ok: Array = choice.opts.filter(func(o): return o.ok)
			var def: Array = ok.filter(func(o): return o.def)
			pick(def[0].k if def else ok.back().k)


# 한 글자씩: 마침표 · 쉼표에서 잠깐 쉬고, 인물마다 정해진 목소리를 냄
func _type(dt: float) -> void:
	_voice_t += dt
	if _pause > 0:
		_pause -= dt
		return
	var before := int(_n)
	_n += SPEEDS[State.settings.speed] * dt
	for i in range(before, mini(int(_n), _plain.length())):
		var c := _plain[i]
		if _voice != "" and _voice_t >= _voice_gap and c not in MUTE:
			Audio.voice(_voice, _think)
			_voice_t = 0
		if c in ".!?…,":
			_n = i + 1
			_pause = 0.07 if c == "," else 0.16
			break
	text.visible_characters = int(_n)
	if _n >= _plain.length():
		finish_typing()


# 알림이 단추를 가리지 않게 n 의 뒤로 보냄 (평소에는 창 바로 뒤)
func toasts_behind(n: Node) -> void:
	n.get_parent().move_child(%Toasts, -1)
	n.get_parent().move_child(%Toasts, n.get_index())


# ───── 선택지 ─────
func choose(prompt: String, opts: Array, timed: float) -> int:
	skip = false
	_sync()
	%Prompt.text = DB.wrap(prompt, 660, 24)
	%Prompt.visible = prompt != ""
	_clear(%List)
	var num := 0
	for o in opts:
		var b := button("", func():
			if not o.ok:
				Audio.sfx("deny")
			elif _age > 0.25:   # 대사를 빨리 누르다 막 뜬 선택지를 고르지 않게
				pick(o.k))
		b.custom_minimum_size = Vector2(666, 56)
		if o.ok:
			num += 1
			b.text = "%d  %s" % [num, DB.wrap(o.text, 590, 24)]
			if o.get("seen", false):
				b.add_theme_color_override("font_color", Color("b8b0bc"))
		else:
			b.text = "—  %s\n잠김 · %s" % [DB.wrap(o.text, 590, 24), o.lock]
			b.modulate = Color(0.65, 0.62, 0.7)
		b.set_meta("ok", o.ok)
		%List.add_child(b)
	%TimerBar.visible = timed > 0
	# 인물이 가려지지 않게 위쪽에 (선택지가 많으면 아래로 늘어남)
	var h: float = %Choices.get_combined_minimum_size().y
	%Choices.offset_bottom = maxf(clampf(h + 40, 310, 382 if dialog.visible else 500), h + 10)   # 아주 많으면 대화창을 덮더라도 위가 잘리지 않게
	%Choices.show()
	toasts_behind(%Choices)
	Audio.sfx("choice")
	_age = 0.0
	choice = {"opts": opts, "timed": timed, "left": timed}
	return await chosen


func pick(k: int) -> void:
	if choice.is_empty():
		return
	var o: Dictionary = choice.opts.filter(func(x): return x.k == k)[0]
	choice = {}
	%Choices.hide()
	toasts_behind(modal)
	Audio.sfx("confirm")
	log_lines.append(["▶", o.text])
	chosen.emit(k)


# ───── 알림 ─────
func toast(kind: String, id: String, n: int) -> void:
	if kind == "trust":
		var h := HBoxContainer.new()
		var f := TextureRect.new()
		f.texture = DB.portrait(State.look.get(id, id), "soft" if n > 0 else "sad")
		f.custom_minimum_size = Vector2(40, 40)
		f.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		h.add_child(f)
		h.add_child(label("%s 이 일을 기억할 것이다 " % DB.josa(DB.d.trust[id], "은", "는"), 20))
		h.add_child(label("▲" if n > 0 else "▼", 20, Color("8ad08a") if n > 0 else Color("e0685a")))
		_toast(h, 4.0)
		Audio.sfx("trustUp" if n > 0 else "trustDown")
	elif kind == "name":
		_toast(label("이름을 기억했다 — " + DB.d.names[id].name, 20, DB.AMBER), 4.0)
		Audio.sfx("name")
	elif kind == "skill":
		_toast(label("새 기술 — " + DB.d.skills[id].name, 20, DB.AMBER), 4.0)
		Audio.sfx("levelUp")
	else:
		_toast(label("%s %+d" % [DB.d.items[id].name, n], 20), 4.0)
		Audio.sfx("item")


func toast_text(s: String, quiet := false) -> void:
	_toast(label(s, 20, DB.TEXT if not quiet else DB.DIM), 4.0 if not quiet else 2.4)
	if not quiet:
		Audio.sfx("item")


func _toast(c: Control, secs: float) -> void:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(c)
	%Toasts.add_child(p)
	var t := p.create_tween()
	p.modulate.a = 0
	t.tween_property(p, "modulate:a", 1.0, 0.2)
	t.tween_interval(secs)
	t.tween_property(p, "modulate:a", 0.0, 0.4)
	t.tween_callback(p.queue_free)


# ───── 화면 가리기 · 장 제목 · 쪽지 ─────
func fade(out: bool, secs: float) -> void:
	_fade_id += 1
	var me := _fade_id
	var t := create_tween()
	t.tween_method(func(a):
		if me == _fade_id:   # 겹치면 나중 것만 보임
			fade_rect.color.a = a, fade_rect.color.a, 1.0 if out else 0.0, secs)
	await t.finished


func flash(col: Color, a: float) -> void:
	%Flash.color = Color(col, a)
	create_tween().tween_property(%Flash, "color:a", 0.0, a / 2.5)


func card(a: String, b: String, secs := 3.2) -> void:
	%CardTitle.text = a
	%CardSub.text = b
	%Card.modulate.a = 0
	%Card.show()
	Audio.sfx("card")
	_card_id += 1
	var me := _card_id
	var alpha := func(a):
		if me == _card_id:
			%Card.modulate.a = a
	var t := create_tween()
	t.tween_method(alpha, 0.0, 1.0, 0.8)
	t.tween_interval(secs - 1.4)
	t.tween_method(alpha, 1.0, 0.0, 0.6)
	await t.finished
	if me == _card_id:
		%Card.hide()


func note(head: String, body: String) -> void:
	%NoteTitle.text = head
	%NoteText.text = DB.bb(DB.wrap(body, 560, 20))
	note_box.show()
	_lock_behind()
	Audio.sfx("page")
	_note_at = Time.get_ticks_msec()
	get_tree().paused = true
	await note_closed


func close_note() -> void:
	if not note_box.visible or Time.get_ticks_msec() - _note_at < 400:
		return
	note_box.hide()
	get_tree().paused = false
	_lock_behind()
	Audio.sfx("page")
	note_closed.emit()


# ───── 창 (열려 있는 동안 게임이 멈춤) ─────
## 창을 열고, 내용을 담을 칸을 돌려줌
func open(head: String, closable := true) -> VBoxContainer:
	%ModalTitle.text = head
	%Close.visible = closable
	_clear(%ModalBody)
	%ModalScroll.scroll_vertical = 0
	modal.show()
	_age = 0.0
	_lock_behind()
	get_tree().paused = true
	return %ModalBody


func close() -> void:
	modal.hide()
	_lock_behind()
	get_tree().paused = note_box.visible


## 창에서 고른 값을 돌려줌. 두 번 누른 것이 방금 열린 창에서 곧바로 골라지지 않게, 열리고 잠깐은 받지 않음
func answer(v: Variant) -> void:
	if _age > 0.25:
		Audio.sfx("confirm")
		answered.emit(v)


## 열려 있는 창(메뉴)이 닫힐 때까지 기다림: 게임이 여는 창이 그 위에 겹치지 않게
func settle() -> void:
	while modal_open():
		await get_tree().process_frame


# 창이 열려 있는 동안 방향키가 창 뒤의 단추로 넘어가지 않게
func _lock_behind() -> void:
	var on := modal_open()
	if on:
		get_viewport().gui_release_focus()
	for x: Control in [title, dialog, tag, %Choices, %Battle, %Hud, %Pads]:
		x.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if on else Control.FOCUS_BEHAVIOR_INHERITED


## 글과 단추를 보여 주고 고른 값을 돌려줌 (닫으면 null). options: [[글, 값, 설명?]]
## options: [글, 돌려줄 값, 설명, 잠긴 까닭]
func ask(head: String, lines: Array, options: Array, closable := true) -> Variant:
	var box := open(head, closable)
	for s in lines:
		var l := label("", 20)
		l.text = DB.wrap(s, 760, 20)
		box.add_child(l)
	for o in options:
		var b := button(o[0], func(): answer(o[1]))
		if o.size() > 2:
			b.text += "\n" + DB.wrap(o[2], 740, 24)
		if o.size() > 3 and o[3] != "":
			b.text += "\n잠김 · " + o[3]
			b.disabled = true
		box.add_child(b)
	focus_first()
	var v = await answered
	close()
	return v


func modal_open() -> bool:
	return modal.visible or note_box.visible


func open_log() -> void:
	if game.loading or modal_open():
		return
	Audio.sfx("click")
	var box := open("대사 기록")
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.add_theme_font_size_override("normal_font_size", 20)
	var s := ""
	for l in log_lines:
		if l[0] != "":
			s += "[color=#e0c080]%s[/color]\n" % l[0]
		s += DB.bb(DB.wrap(l[1], 780, 20)) + "\n\n"
	r.text = s
	box.add_child(r)
	await get_tree().process_frame
	await get_tree().process_frame
	%ModalScroll.scroll_vertical = 1000000
	await answered
	close()


func _clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


# ───── 키보드 · 게임패드 ─────
var _keys := false   # 마지막에 쓴 것이 키보드 · 게임패드인지
var _down := {}      # 눌려 있는 마우스 단추


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:   # 다른 창으로 가면 뗌이 오지 않음
		_down.clear()



## 키보드로 고르던 중이면 새로 뜬 단추의 첫 번째에 표시
func focus_first() -> void:
	if _keys:
		var list := _buttons()
		if list:
			var b: Button = list[0]
			await get_tree().process_frame
			if is_instance_valid(b) and b.is_inside_tree():   # 그새 창이 닫혔을 수 있음
				b.grab_focus()


func _input(e: InputEvent) -> void:
	if e is InputEventMouse or not e.is_pressed():
		if e is InputEventMouseButton:
			_keys = false
			# 터치와 마우스가 겹쳐 떼지 않은 단추가 또 눌리면 엔진이 꺼지므로 받지 않음
			if e.button_index > MOUSE_BUTTON_MIDDLE:   # 휠은 그대로
				return
			if e.pressed == _down.has(e.button_index):
				get_viewport().set_input_as_handled()
			elif e.pressed:
				_down[e.button_index] = true
			else:
				_down.erase(e.button_index)
		return
	_keys = true
	if note_box.visible:
		if e.is_action("act") or e.is_action("menu"):
			close_note()
		get_viewport().set_input_as_handled()
		return
	if modal.visible and e.is_action("menu"):
		if %Close.visible:
			Audio.sfx("cancel")
			answered.emit(null)
		get_viewport().set_input_as_handled()
		return
	var list := _buttons()
	if modal.visible and list.size() < 2 and (e.is_action("ui_down") or e.is_action("ui_up")):   # 읽는 창은 굴림
		%ModalScroll.scroll_vertical += 60 if e.is_action("ui_down") else -60
		get_viewport().set_input_as_handled()
		return
	if list.is_empty():
		return
	var n: int = e.keycode - KEY_1 if e is InputEventKey else -1
	if n >= 0 and n < list.size() and not modal.visible and not title.visible:
		list[n].pressed.emit()
		get_viewport().set_input_as_handled()
	elif (e.is_action("ui_down") or e.is_action("ui_up") or not choice.is_empty() and e.is_action("ui_focus_next") or modal.visible and e.is_action("act")) and get_viewport().gui_get_focus_owner() == null:
		list[0].grab_focus()
		Audio.sfx("move")
		get_viewport().set_input_as_handled()


## 지금 고를 수 있는 단추들
func _buttons() -> Array:
	var box: Node = null
	if modal.visible:
		box = %ModalBody
	elif not choice.is_empty():
		box = %List
	elif title.visible:
		box = %TitleMenu
	elif %Battle.visible:
		box = %Commands
	if box == null:
		return []
	return box.find_children("*", "Button", true, false).filter(func(b): return not b.disabled and b.get_meta("ok", true))
