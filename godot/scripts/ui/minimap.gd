extends Control
## 작은 지도: 보이는 칸, 나가는 길(초록) · 사람(노랑) · 나(파랑)


func _process(_dt: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var w: World = owner.world
	if w == null or w.stage == null:
		return
	var y := roundf(size.y / 2)
	var k := size.x / w.stage.width
	draw_rect(Rect2(0, y - 1, size.x, 2), Color("3a3448"))
	var view := Rect2(w.cam_x * k, y - 9, DB.VIEW.x * k, 18)
	draw_rect(view, Color(0.94, 0.72, 0.38, 0.1))
	draw_rect(view, Color(0.94, 0.72, 0.38, 0.55), false, 1)
	for h in w.stage.hotspots():
		var x := roundf(owner.explore.x_of(h) * k)
		if h.kind == Hotspot.Kind.EXIT:
			draw_rect(Rect2(x - 2, y - 6, 4, 12), Color("5fd38a"))
		elif h.kind == Hotspot.Kind.NPC:
			draw_rect(Rect2(x - 2, y - 2, 4, 4), Color("f2cf4a"))
	var P: Character = w.actors.get("ian")
	if P:
		draw_rect(Rect2(roundf(P.position.x * k) - 3, y - 3, 6, 6), Color("4aa8ff"))
