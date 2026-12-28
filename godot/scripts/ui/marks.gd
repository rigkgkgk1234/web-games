class_name Marks
extends Control
## 어둠에 가려지지 않는 표시: 나가는 길 화살표 · 걸어갈 곳 · 전투의 체력과 의도 · 피해 숫자.
## 무대와 같은 좌표(480×270)로 두 배 크게 그립니다.

var texts: Array[Dictionary] = []
var t := 0.0
@onready var game: Game = owner


func float_text(at: Vector2, s: String, col: Color, big := false) -> void:
	texts.append({"p": at, "s": s, "col": col, "big": big, "t": 0.0, "dur": 1.2 if big else 0.95})


## 이 자리 위에 숫자가 떠 있는지
func covered(x: float) -> bool:
	return texts.any(func(e): return absf(e.p.x - x) < 26)


func text(s: String, x: float, y: float, col: Color, size := 12.0, outline := 0, f: Font = DB.font) -> void:
	var px := roundi(size * 2)
	draw_set_transform(Vector2(x, y) * 2 - Vector2(f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x / 2, 0))
	if outline:
		draw_string_outline(f, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, outline, Color(0.06, 0.05, 0.09, col.a))
	draw_string(f, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	draw_set_transform(Vector2.ZERO, 0, Vector2(2, 2))


func box(x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(x, y, w, h), col)


func _process(dt: float) -> void:
	t += dt
	for e in texts:
		e.t += dt
	texts = texts.filter(func(e): return e.t < e.dur)
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, Vector2(2, 2))
	if game.explore.active:
		game.explore.draw_marks(self)
	if game.battle.active:
		game.battle.draw_marks(self)
	for e in texts:
		var k: float = e.t / e.dur
		var pop := 1.0 + maxf(0, 0.25 - k) * 1.2
		var a := 1.0 - (k - 0.7) / 0.3 if k > 0.7 else 1.0
		text(e.s, e.p.x - game.world.cam_x, e.p.y - 14 * minf(1, k * 3) - k * 6, Color(e.col, a), (15.0 if e.big else 12.0) * pop, 8, DB.bold)
