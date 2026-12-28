extends Node2D
## 호수의 잔물결과 달빛. (Parallax2D 아래에 두면 배경과 함께 움직임)

@export var top := 163.0
@export var width := 528.0
@export var moon_x := 360.0
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	for i in int(26 * width / 480):
		var y := top + 4 + (i * 37) % 101
		var x := fmod(i * 97 + _t * (6 + i % 5), width + 60) - 30
		draw_rect(Rect2(roundf(x), y, 6 + (i % 4) * 3, 1), Color(0.63, 0.7, 0.86, 0.18))
	for k in 9:
		var w := 10 - k * 0.6 + sin(_t * 2 + k) * 3
		var x := moon_x - w / 2 + sin(_t * 1.3 + k * 1.7) * 2
		draw_rect(Rect2(roundf(x), top + 3 + k * 4, roundf(w), 1), Color(0.86, 0.89, 0.94, 0.32 - k * 0.025))
