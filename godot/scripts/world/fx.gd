class_name Fx
extends Node2D
## 짧은 효과: 흩날리는 조각 · 베기 · 빛 고리 · 빛기둥 (무대 좌표)

var parts: Array[Dictionary] = []
var shapes: Array[Dictionary] = []
var _t := 0.0


func burst(at: Vector2, col: Color, n := 12, sp := 60.0, up := 0.0, g := 60.0) -> void:
	for i in n:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(sp * 0.3, sp) - Vector2(0, up)
		parts.append({"p": at, "v": v, "life": randf_range(0.3, 0.8), "col": col, "s": 2 if randf() < 0.3 else 1, "g": g, "drag": 1.2, "wind": 0.0, "wob": 0.0, "ph": 0.0, "fk": 2.0, "fl": false})


## 빛에 닿은 재가 바람에 실려 흩날리고, 그 사이로 불씨 몇 점이 떠오름
func scatter_ash(at: Vector2) -> void:
	for i in 66:
		var ember := i >= 52
		var ang := randf_range(-2.0, -0.2) if ember else randf_range(-1.15, 0.55)
		var v := Vector2.from_angle(ang) * (randf_range(20, 70) if ember else randf_range(30, 110))
		var col: Color = [Color("ffe2a0"), Color("ffb860"), Color("ff8a40")].pick_random() if ember else [Color("f2eef4"), Color("d6d2dc"), Color("b4b0bc"), Color("8e8a96"), Color("6a6672")].pick_random()
		parts.append({"p": at + Vector2(randf_range(-6, 6), randf_range(-12, 10)), "v": v, "life": randf_range(0.8, 1.5), "col": col, "s": 2 if not ember and randf() < 0.25 else 1,
			"g": -22.0 if ember else 20.0, "drag": 2.2 if ember else 3.0, "wind": 0.0 if ember else 20.0, "wob": randf_range(4, 10), "ph": randf() * TAU, "fk": 1.8, "fl": ember})


## 재가 머리 위에서 내려앉음
func ash_fall(x: float, head: float) -> void:
	for i in 12:
		var y := head - 18 - randf() * 26
		var vy := randf_range(34, 50)
		parts.append({"p": Vector2(x + randf_range(-6, 6), y), "v": Vector2(0, vy), "life": (head + 4 + randf() * 30 - y) / vy, "col": Color("c2bec6") if randf() < 0.5 else Color("a4a0aa"), "s": 1, "g": 0.0, "drag": 0.0, "wind": 0.0, "wob": 0.0, "ph": 0.0, "fk": 2.0, "fl": false})


func ring(at: Vector2, col: Color, r := 22.0, dur := 0.4) -> void:
	shapes.append({"k": "ring", "p": at, "col": col, "r": r, "t": 0.0, "dur": dur})


func slash(at: Vector2, col: Color, dir: int) -> void:
	shapes.append({"k": "slash", "p": at, "col": col, "dir": dir, "t": 0.0, "dur": 0.22})


func pillar(x: float, col := Color("fff6d0"), dur := 0.9) -> void:
	shapes.append({"k": "pillar", "p": Vector2(x, 0), "col": col, "t": 0.0, "dur": dur})


func clear() -> void:
	parts.clear()
	shapes.clear()


func _process(dt: float) -> void:
	_t += dt
	for p in parts:
		p.v *= exp(-p.drag * dt)
		p.v += Vector2(p.wind, p.g) * dt
		p.p += (p.v + Vector2(sin(_t * 5 + p.ph) * p.wob, 0)) * dt
		p.life -= dt
	parts = parts.filter(func(p): return p.life > 0)
	for s in shapes:
		s.t += dt
	shapes = shapes.filter(func(s): return s.t < s.dur)
	queue_redraw()


func _draw() -> void:
	for p in parts:
		var a := clampf(p.life * p.fk, 0, 1)
		if p.fl:
			a *= 0.55 + 0.45 * sin(_t * 32 + p.ph * 5)
		draw_rect(Rect2(p.p.round(), Vector2(p.s, p.s)), Color(p.col, a))
	for s in shapes:
		var k: float = s.t / s.dur
		var c := Color(s.col, 1 - k)
		match s.k:
			"ring":
				draw_arc(s.p, s.r * (0.2 + k), 0, TAU, 24, c, 2)
			"pillar":
				var w := 18 * (1 - k * 0.5)
				draw_rect(Rect2(s.p.x - w / 2, 0, w, 270), Color(s.col, (1 - k) * 0.8))
			"slash":
				var a0 := -1.2 + k * 0.6 + (PI if s.dir < 0 else 0.0)
				draw_arc(s.p - Vector2(s.dir * 6, 0), 16, a0, a0 + 1.9, 12, c, 3 - k * 2)
