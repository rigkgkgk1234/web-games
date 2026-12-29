class_name Character
extends Node2D
## 무대 위의 사람 · 괴물. 그림은 assets/chars/<외형>.tres (SpriteFrames) 를 씁니다.

signal arrived

var id := ""
var look := ""
var kind := "char"        # char 사람 · mon 괴물 (자세가 따로 없음) · ghost 재그림자가 된 사람
var mon := false
var face := 1
var pose := ""            # 비어 있으면 서 있기 / 걷기를 알아서
var walking := false
var target := NAN
var speed := 62.0
var fade := 0.0           # 초마다 더해지는 투명도
var light_on := true
var light_r := 70.0:      # 든 등불의 밝은 반지름
	set(x):
		light_r = x
		lamp.radius = x
var flash_t := 0.0
var hurt_t := 0.0
var rest_pose := ""       # 전투: 맞은 뒤 돌아갈 자세
var busy := false
var ash_level := 0        # 재가 묻은 정도 0 ~ 2
var rate := 1.0           # 빨리 넘기기 배율

@onready var body: Node2D = $Body
@onready var sprite: AnimatedSprite2D = $Body/Sprite
@onready var ash: Sprite2D = $Body/Ash
@onready var lamp: LampLight = $Body/Lamp


func set_look(l: String, k := kind) -> void:
	look = l
	kind = k
	mon = k == "mon"
	sprite.sprite_frames = load("res://assets/chars/%s%s.tres" % [l, "_ghost" if k == "ghost" else ""])
	sprite.offset = Vector2(-DB.d.mons[l].ax, -DB.d.mons[l].foot) if mon else Vector2(-22, -51)
	set_ash(0)
	_show()
	queue_redraw()


func top() -> float:
	return DB.d.mons[look].top if mon else DB.d.chars[look].top


func set_ash(k: int) -> void:
	ash_level = k
	ash.visible = k > 0
	if k > 0:
		ash.texture = load("res://assets/chars/%s_ash%d.png" % [look, k])


func walk_to(x: float, sp: float) -> void:
	target = x
	speed = sp
	walking = true


func _process(delta: float) -> void:
	var dt := delta * rate
	if walking and not is_nan(target):
		var d := target - position.x
		face = 1 if d >= 0 else -1
		if absf(d) <= speed * dt:
			position.x = target
			target = NAN
			walking = false
			arrived.emit()
		else:
			position.x += signf(d) * speed * dt
	if fade != 0:
		modulate.a = clampf(modulate.a + fade * dt, 0, 1)
		if modulate.a == 0 or modulate.a == 1:
			fade = 0
	flash_t -= delta
	if hurt_t > 0:
		hurt_t -= delta
		if hurt_t <= 0 and pose == "hurt":
			pose = rest_pose
	_show()


func _show() -> void:
	body.scale.x = face
	sprite.self_modulate = Color(3, 3, 3) if flash_t > 0 else Color.WHITE
	if kind == "ghost":   # 둥실거리며 흐릿하게
		var t := Time.get_ticks_msec() / 1000.0
		sprite.position.y = -roundf(sin(t * 2) * 2)
		sprite.self_modulate.a = 0.75 + sin(t * 3) * 0.12
	if mon:
		sprite.play("idle")
		lamp.visible = false
		return
	var anim := pose if pose != "" else ("walk" if walking else "idle")
	var p := DB.POSES.find(anim)
	if p >= 0 and not sprite.sprite_frames.has_animation(anim):   # "walk1" 처럼 한 장면만
		sprite.animation = anim.left(-1)
		sprite.frame = anim.right(1).to_int()
		sprite.pause()
	else:
		if sprite.animation != anim or not sprite.is_playing():
			sprite.play(anim)
		if p < 0:
			p = DB.POSES.find(anim + str(sprite.frame))
	ash.frame = p
	var L: Dictionary = DB.d.chars[look].light
	lamp.visible = light_on and not L.is_empty() and modulate.a > 0.3
	if lamp.visible:
		lamp.position = Vector2(L[DB.POSES[p]][0], L[DB.POSES[p]][1])


func _draw() -> void:
	if kind == "ghost":
		return
	draw_rect(Rect2(-7, -1, 14, 2), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(-5, 1, 10, 1), Color(0, 0, 0, 0.35))
