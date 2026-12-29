extends Control
## 전투 화면 위쪽 · 아래쪽 표: kind 에 따라 빛 막대 · 행동 순서 · 일행 상태를 그립니다.

@export_enum("light", "timeline", "party") var kind := "light"

const BG := Color(0.05, 0.04, 0.07, 0.85)
const LINE := Color("6a5640")
const STATES := {"guard": "방어", "bulwark": "모두 지킴", "protectedBy": "수호받음", "taunt": "도발", "evade": "회피", "atkUp": "공격↑", "vuln": "취약", "defUp": "방어↑", "dr": "피해↓", "ashGuard": "재 막음", "counter": "반격", "endure": "불굴", "hidden": "숨음", "regen": "회복", "poison": "독", "burn": "불", "stun": "기절"}
var _new := 0
var _new_t := 0.0

@onready var game: Game = get_tree().current_scene


## 방금 찬 빛 칸을 반짝이게
func gained(n: int) -> void:
	_new = n
	_new_t = 0.5


func _process(dt: float) -> void:
	if _new_t > 0:
		_new_t -= dt
		queue_redraw()


func _gui_input(e: InputEvent) -> void:
	# 일행 칸을 눌러서도 대상을 고를 수 있음
	if kind == "party" and e is InputEventMouseButton and e.pressed:
		var L := _heroes()
		var i := int(e.position.x / (_wide(L.size()) + 6))
		if i < L.size() and game.battle.targeted(L[i]):
			Audio.sfx("confirm")
			game.battle._targets[L[i]].call()


func _heroes() -> Array:
	var L := game.battle.B.units.filter(func(u): return u.hero)
	L.sort_custom(func(a, b): return a.row < b.row)
	return L


# 일행 칸의 폭 (셋까지는 넉넉하게, 넷부터는 화면에 맞게 줄임)
func _wide(n: int) -> int:
	return mini(268, (954 - 6 * n) / n)


static func _state(B: BattleCore, u: BattleCore.Unit) -> String:
	var s := u.st
	var out: PackedStringArray = []
	if u.channel and not u.dead:
		out.append("이름 부르는 중")
	for k in STATES:
		if s.has(k):
			out.append(STATES[k])
	if not u.dead and B.party().any(func(p): return p.st.has("wall")):   # 방패벽은 일행 모두를 지킴
		out.append("방패벽")
	if s.get("shield", 0):
		out.append("장막 %d" % s.shield)
	return " ".join(out)


func _panel(r: Rect2, line := LINE) -> void:
	draw_rect(r, BG)
	draw_rect(r.grow(-1), line, false, 2)


func _str(s: String, x: float, y: float, col: Color, f: Font = DB.small, size := 20) -> void:
	draw_string(f, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _draw() -> void:
	var V := game.battle if game else null
	if V == null or V.B == null:
		return
	match kind:
		"light":
			_panel(Rect2(Vector2.ZERO, size))
			_str("빛", 8, 23, DB.AMBER)
			for i in 10:
				var r := Rect2(34 + i * 14, 8, 12, 16)
				var on := i < V.B.light
				draw_rect(r, Color("2a2230") if not on else DB.AMBER)
				if on:
					draw_rect(r.grow(-2), Color("ffe0a0"))
					if _new_t > 0 and i >= V.B.light - _new:
						draw_rect(r.grow(_new_t * 6), Color(1, 0.98, 0.9, _new_t * 2))
				draw_rect(r.grow(-1), Color("c08040") if on else Color("4a3a30"), false, 2)
		"timeline":
			_panel(Rect2(Vector2.ZERO, size))
			var L := V.B.timeline(8)
			for i in L.size():
				var u: BattleCore.Unit = L[i]
				var r := Rect2(8 + i * 44, 6, 40, 40)
				draw_rect(r, Color("2a2234"))
				if u.mon:
					var M: Dictionary = DB.d.mons[u.look]
					var s := 48.0 if u.huge else 28.0 if u.big else 20.0
					draw_texture_rect_region(DB.sheet(u.look), r, Rect2(minf(M.eye[0] - s * 0.55, M.w - s), maxf(0, M.eye[1] - s * 0.4), s, s))
				else:
					draw_texture_rect_region(DB.portrait(u.look).atlas, r, Rect2(8, 4, 48, 48))
				draw_rect(r.grow(-1), Color("6a8ab0") if u.hero else Color("a05a4a"), false, 2)
				if i == 0 and V.cur == u:
					draw_rect(r.grow(1), DB.AMBER, false, 2)
		"party":
			var L := _heroes()
			for i in L.size():
				var u: BattleCore.Unit = L[i]
				var v: Dictionary = V.shown(u)
				var w := _wide(L.size())
				var bw := w - 82
				var x := i * (w + 6)
				var col := DB.AMBER if V.cur == u else Color("3a3040")
				if V.targeted(u):
					col = Color("8ad08a")
				_panel(Rect2(x, 0, w, 46), col)
				var dim := Color(1, 1, 1, 0.45 if v.dead else 1.0)
				_str(u.name, x + 10, 31, Color("e0c080") * dim, DB.font, 24)
				var k := float(v.hp) / u.max_hp
				draw_rect(Rect2(x + 72, 7, bw, 8), Color("2a1a1a"))
				draw_rect(Rect2(x + 72, 7, bw * k, 8), Color("e06a4a") if k < 0.3 else Color("8abf74"))
				if v.sh:
					draw_rect(Rect2(x + 72, 7, bw * minf(1, float(v.sh) / u.max_hp), 3), Color("a8c8ff"))
				var st := "" if v.dead else _state(V.B, u)
				if st != "":
					draw_rect(Rect2(x, -24, minf(w, DB.small.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 12), 22), BG)
					draw_string(DB.small, Vector2(x + 6, -7), st, HORIZONTAL_ALIGNMENT_LEFT, w - 8, 20, Color("a8c8ff"))
				_str("%d/%d" % [v.hp, u.max_hp] if w > 200 else str(v.hp), x + 72, 37, DB.DIM.lightened(0.3) * dim)
				var dot := 13 if w > 200 else 9
				for j in u.ash_max:
					var c := Vector2(x + w - 10 - (u.ash_max - j) * dot + 5, 30)
					draw_arc(c, 4, 0, TAU, 12, Color("c8c4d0") if j < v.ash else Color("5a5464"), 2)
					if j < v.ash:
						draw_circle(c, 4, Color("c8c4d0"))
				if w > 240:
					_str("재", x + w - 10 - u.ash_max * 13 - 24, 37, DB.DIM)
