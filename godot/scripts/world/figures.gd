extends Node2D
## 회색 속에 서 있는 희미한 사람 형체들. 카메라를 따라가되 느리게 지나가고, 옅어졌다 짙어집니다.

var _t := randf() * 100.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var cam := roundf(-get_canvas_transform().origin.x)
	var span := DB.VIEW.x + 100
	for i in 7:
		var x := cam + roundf(fposmod(i * 173 - cam * 0.7 + _t * (3 if i % 2 else -3), span) - 50)
		var y := 150 + i % 3 * 8
		var col := Color(Color("5a5866"), 0.12 + 0.08 * sin(_t * 0.8 + i))
		draw_rect(Rect2(x, y, 6, 18), col)
		draw_rect(Rect2(x + 1, y - 5, 4, 5), col)
