@tool
class_name LampLight
extends PointLight2D
## 등불 · 창문 빛. 둘레의 어둠을 걷어 내고(PointLight2D) 따뜻한 빛을 번지게 합니다(Glow).

const TEX: Texture2D = preload("res://assets/fx/light.tres")

@export var radius := 60.0:
	set(x):
		radius = x
		_fit()
@export var glow_color := Color("ffc060"):
	set(x):
		glow_color = x
		_fit()
## 일렁이는 정도 (0 = 가만히)
@export_range(0, 1) var flicker := 0.12

## 대본에서 끄고 켤 때 부르는 이름 (@light 이름 off · on · dim 0.5)
@export var id := ""

var dim := 1.0:    # 빛의 크기 배율 (0 = 꺼짐)
	set(x):
		dim = x
		visible = x > 0
		_fit()
var dark := 0.35   # 지금 무대의 어둠 (stage.gd 가 알려 줌)
var _t := randf() * 10.0
var _glow: Sprite2D


func _ready() -> void:
	texture = TEX
	energy = 1.0
	blend_mode = Light2D.BLEND_MODE_MIX   # 빛이 겹쳐도 본래 색보다 밝아지지 않게
	_glow = Sprite2D.new()
	_glow.texture = TEX
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_glow.material = m
	add_child(_glow)
	_fit()


func set_dark(x: float) -> void:
	dark = x
	_fit()


func _fit() -> void:
	texture_scale = radius * dim * 2.0 / TEX.width
	if _glow:
		_glow.scale = Vector2.ONE * texture_scale * 0.6
		_glow.modulate = Color(glow_color * (0.22 * (0.4 + dark)), 1.0)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or flicker == 0:
		return
	_t += delta
	texture_scale = radius * dim * 2.0 / TEX.width * (1.0 + sin(_t * 7.3) * flicker * 0.5 + sin(_t * 13.1) * flicker * 0.3)
