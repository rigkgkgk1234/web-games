extends Node2D
## 모닥불의 불꽃. (빛은 소품의 LampLight 가 맡음)

@export var small := false
var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var s := 0.7 if small else 1.0
	for i in 14:
		var up := fmod(_t * 30 + i * 9, 20 * s)
		var k := up / (20 * s)
		var x := sin(_t * 9 + i * 1.7) * 4 * s + (i % 5 - 2) * 2 * s
		var sz := maxf(1, roundf((1 - k) * 4 * s))
		draw_rect(Rect2(roundf(x), roundf(-up), sz, sz), Color("fff0a0") if k < 0.3 else Color("ffa040") if k < 0.6 else Color("d04a20"))
