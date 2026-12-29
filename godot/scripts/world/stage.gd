@tool
class_name Stage
extends Node2D
## 무대 하나. 배경(Layers) · 소품(Props) · 조사할 곳(Hotspots) · 앞을 가리는 것(Front)을 편집 화면에서 옮기고 바꿀 수 있습니다.

@export var place := ""
@export var width := 480:
	set(x):
		width = x
		queue_redraw()
@export_file("*.ogg") var music := ""
@export_file("*.ogg") var ambience := ""
## 어두운 정도 (0 밝음 ~ 1 깜깜). 등불이 이 어둠을 걷어 냅니다.
@export_range(0, 1) var dark := 0.0:
	set(x):
		dark = x
		_shade()
## 어둠의 색
@export var night := Color8(4, 4, 12)
## 화면 전체에 입히는 색 (sepia = 지난 일)
@export_enum("none", "sepia") var filter := "none"

var base_dark := 0.0   # 이 무대의 본래 어둠 (대본의 @dark 가 잠깐 바꿨다가 되돌림)


func _ready() -> void:
	base_dark = dark
	_shade()


func _shade() -> void:
	if not is_inside_tree():
		return
	var m := get_node_or_null("Dark") as CanvasModulate
	if m:
		m.color = Color(1 - dark, 1 - dark, 1 - dark)
	for l in find_children("*", "PointLight2D", true, false):
		if l is LampLight:
			l.set_dark(dark)


## 이름 붙은 등불의 밝기 배율 (없는 이름은 1 = 본래대로)
func set_lights(dims: Dictionary) -> void:
	for l in find_children("*", "PointLight2D", true, false):
		if l is LampLight and l.id != "":
			l.dim = dims.get(l.id, 1.0)
	var core := get_node_or_null("Lampcore") as Node2D   # 대등이 깨지면 수정도 사라짐
	if core:
		core.visible = dims.get("lamp", 1.0) > 0


## 지금 조사할 수 있는 곳 (조건이 맞는 것만)
func hotspots() -> Array[Hotspot]:
	var out: Array[Hotspot] = []
	var n := get_node_or_null("Hotspots")
	if n:
		out.assign(n.get_children().filter(func(h): return Cond.check(h.when, State.val)))
	return out


# 편집 화면에서 땅의 높이와 무대 폭을 보여 주는 안내선
func _draw() -> void:
	if Engine.is_editor_hint():
		draw_rect(Rect2(0, 0, width, 270), Color(1, 0.7, 0.3, 0.5), false, 1)
		draw_line(Vector2(0, 200), Vector2(width, 200), Color(1, 0.7, 0.3, 0.3), 1)
