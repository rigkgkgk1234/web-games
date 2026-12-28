@tool
class_name CondSprite
extends Sprite2D
## 이야기에 따라 나타나고 사라지는 소품 (시신 → 무덤, 캐면 사라지는 약초 …)

## 보이는 조건 (대본의 조건식. 예: !cart_done)
@export var when := ""


func _process(_dt: float) -> void:
	if not Engine.is_editor_hint():
		visible = Cond.check(when, State.val)
