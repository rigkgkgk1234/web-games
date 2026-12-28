extends Node2D
## 땅에 깔린 안개: 옅은 띠 위로 조각들이 피어올랐다가 늘어지며 흩어집니다. 카메라를 따라가며 화면 폭만큼만 그립니다.

const TEX: Texture2D = preload("res://assets/fx/fog.png")   # 220×96 조각 여섯 장
const MARGIN := 260.0

@export var height := 60.0
## 색과 짙기 (투명도)
@export var color := Color(0.7, 0.67, 0.65, 0.3)
var _t := randf() * 100.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var cam := roundf(-get_canvas_transform().origin.x)
	var w := DB.VIEW.x
	# 옅은 바탕 띠
	var ys := [-height * 0.4, height * 0.32, height * 1.2]
	var none := Color(color, 0)
	var mid := Color(color, color.a * 0.6)
	for i in 2:
		var top := none if i == 0 else mid
		var low := mid if i == 0 else none
		draw_polygon([Vector2(cam, ys[i]), Vector2(cam + w, ys[i]), Vector2(cam + w, ys[i + 1]), Vector2(cam, ys[i + 1])], [top, top, low, low])
	# 떠다니는 조각
	var span := w + MARGIN * 2
	var big := height / 60
	for i in int(14 + big * 8):
		var period := 11.0 + (i * 7) % 9
		var life := _t / period + i * 0.618
		var ph := fmod(life, 1.0)
		_rng.seed = i * 7919 + int(life) * 104729 + 17
		var f := 0.45 + _rng.randf() * 0.35   # 멀수록 느리게 지나감
		var sc := (0.7 + _rng.randf() * 0.7) * (0.8 + big * 0.2) * (0.7 + f * 0.6)
		var size := Vector2(220 * sc * (0.85 + ph * 0.75), 96 * sc * (1.1 - ph * 0.45))   # 늙을수록 옆으로 퍼지고 얇아짐
		var x := fposmod(_rng.randf() * span + ph * (3 + _rng.randf() * 6) * period - cam * f, span) - MARGIN
		var y := _rng.randf() * height - ph * 6
		var a := minf(1, color.a * 3.4 * sin(PI * ph) * (0.7 + _rng.randf() * 0.5))
		var src := Rect2(_rng.randi() % 6 * 220, 0, 220, 96)
		draw_texture_rect_region(TEX, Rect2(Vector2(cam + x, y) - size / 2, size), src, Color(color, a))
