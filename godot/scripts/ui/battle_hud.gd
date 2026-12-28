extends Control
## 전투 화면 위쪽 · 아래쪽 표: kind 에 따라 빛 막대 · 행동 순서 · 일행 상태를 그립니다.

@export_enum("light", "timeline", "party") var kind := "light"

const BG := Color(0.05, 0.04, 0.07, 0.85)
const LINE := Color("6a5640")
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
		var i := int(e.position.x / 274)
		var L := _heroes()
		if i < L.size() and game.battle.targeted(L[i]):
			Audio.sfx("confirm")
			game.battle._targets[L[i]].call()


func _heroes() -> Array:
	var L := game.battle.B.units.filter(func(u): return u.hero)
	L.sort_custom(func(a, b): return a.row < b.row)
	return L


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
					draw_texture_rect_region(preload("res://assets/chars/shade.png"), r, Rect2(11, 2, 20, 20))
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
				var x := i * 274
				var col := DB.AMBER if V.cur == u else Color("3a3040")
				if V.targeted(u):
					col = Color("8ad08a")
				_panel(Rect2(x, 0, 268, 46), col)
				var dim := Color(1, 1, 1, 0.45 if v.dead else 1.0)
				_str(u.name, x + 10, 31, Color("e0c080") * dim, DB.font, 24)
				var k := float(v.hp) / u.max_hp
				draw_rect(Rect2(x + 72, 7, 186, 8), Color("2a1a1a"))
				draw_rect(Rect2(x + 72, 7, 186 * k, 8), Color("e06a4a") if k < 0.3 else Color("8abf74"))
				_str("%d/%d" % [v.hp, u.max_hp], x + 72, 37, DB.DIM.lightened(0.3) * dim)
				for j in u.ash_max:
					var c := Vector2(x + 258 - (u.ash_max - j) * 13 + 5, 30)
					draw_arc(c, 4, 0, TAU, 12, Color("c8c4d0") if j < v.ash else Color("5a5464"), 2)
					if j < v.ash:
						draw_circle(c, 4, Color("c8c4d0"))
				_str("재", x + 258 - u.ash_max * 13 - 24, 37, DB.DIM)
