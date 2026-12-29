extends Node2D
## 대등: 숨 쉬듯 커졌다 작아지는 수정과, 그 안에서 맴도는 얼굴들. (빛은 소품의 LampLight 가 맡음)

var _t := randf() * 100.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _gem(w: float, h: float, col: Color) -> void:
	var p := 1 + sin(_t * 1.7) * 0.06
	draw_colored_polygon([Vector2(0, -h * p), Vector2(w * p, 0), Vector2(0, h * p), Vector2(-w * p, 0)], col)


func _draw() -> void:
	_gem(28, 60, Color("c8d4f0"))
	_gem(16, 40, Color("f4f8ff"))
	for i in 9:
		var at := (Vector2.from_angle(_t * 0.6 + i / 9.0 * TAU) * Vector2(12, 34)).round()
		draw_rect(Rect2(at - Vector2(2, 2), Vector2(4, 4)), Color(0.35, 0.39, 0.55, 0.8))
		for x in [-1, 1]:
			draw_rect(Rect2(at + Vector2(x, -1), Vector2(1, 1)), Color(1, 1, 1, 0.9))
