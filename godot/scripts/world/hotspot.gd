@tool
class_name Hotspot
extends Node2D
## 조사할 수 있는 사람 · 사물 · 나가는 길. 무대의 Hotspots 아래에 놓고 옆으로 끌어 옮기면 됩니다.

enum Kind { NPC, SPOT, EXIT }

@export var kind := Kind.SPOT:
	set(x):
		kind = x
		queue_redraw()
## 이름표에 보이는 이름
@export var label := ""
## 말을 걸거나 조사했을 때 실행할 대본 라벨 (story/*.txt 의 == 라벨)
@export var run := ""
## 사람의 외형 (assets/chars 의 파일 이름)
@export var look := "":
	set(x):
		look = x
		var path := "res://assets/chars/%s.png" % look
		_preview = load(path) if Engine.is_editor_hint() and look != "" and ResourceLoader.exists(path) else null
		queue_redraw()
## 처음 바라보는 쪽 · 나가는 길의 방향 (-1 왼쪽, 1 오른쪽)
@export_enum("왼쪽:-1", "오른쪽:1") var face := -1:
	set(x):
		face = x
		queue_redraw()
## 이름표가 뜨는 높이 (사물만)
@export var height := 36.0:
	set(x):
		height = x
		queue_redraw()
## 이야기를 이어 가는 데 꼭 들러야 하는 곳 — 머리 위에 ! 표시
@export var must := false
## 이 조건이 맞을 때만 있음 (대본의 조건식. 비워 두면 늘 있음)
@export var when := ""
## 처음 자세 (사람만. 예: kneel)
@export var pose := ""
## 이름표의 앞말 (비워 두면 대화 · 조사 · 이동)
@export var verb_text := ""


var _preview: Texture2D   # 편집 화면에서 보여 줄 그림


func verb() -> String:
	return verb_text if verb_text != "" else ["대화", "조사", "이동"][kind]


# 편집 화면에서만 보이는 그림
func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	if kind == Kind.NPC and _preview:
		draw_set_transform(Vector2.ZERO, 0, Vector2(face, 1))
		draw_texture_rect_region(_preview, Rect2(-22, -51, 44, 54), Rect2(0, 0, 44, 54))
	else:
		var c := Color("5fd38a") if kind == Kind.EXIT else Color("9ac0ff")
		draw_line(Vector2.ZERO, Vector2(0, -height), c, 1)
		draw_circle(Vector2(0, -height), 3, c)
