extends Node
## 자동 로드 `DB`: 수치 · 이름표와 글자 다루는 도우미.
## 수치는 data/game.json 에 있습니다 (웹판 js/data 에서 뽑음).

const GROUND := 200.0
const VIEW := Vector2(480, 270)
const AMBER := Color("f0b860")
const TEXT := Color("ece4d4")
const DIM := Color("9a92a0")
const POSES := ["idle0", "idle1", "walk0", "walk1", "walk2", "walk3", "atk0", "atk1", "cast", "hurt", "guard", "kneel"]

var d: Dictionary
var font: Font = preload("res://assets/fonts/Galmuri11.woff")
var bold: Font = preload("res://assets/fonts/Galmuri11-Bold.woff")
var _faces := {}     # 외형 → 초상 그림 (한 번 읽은 것은 계속 들고 있음)
var small: Font = preload("res://assets/fonts/Galmuri9.woff")


func _init() -> void:
	d = JSON.parse_string(FileAccess.get_file_as_string("res://data/game.json"))


func portrait(look: String, expr := "neutral") -> AtlasTexture:
	var t := AtlasTexture.new()
	if not _faces.has(look):
		_faces[look] = load("res://assets/portraits/%s.png" % look)
	t.atlas = _faces[look]
	t.region = Rect2(maxi(0, d.expr_order.find(expr)) * 64, 0, 64, 64)
	return t


## 괴물 그림판
func sheet(id: String) -> Texture2D:
	var k := "mon:" + id
	if not _faces.has(k):
		_faces[k] = load("res://assets/chars/%s.png" % id)
	return _faces[k]


## 받침에 맞는 조사 붙이기
static func josa(word: String, a: String, b: String) -> String:
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return word + b
	return word + (a if (c - 0xAC00) % 28 else b)


## 화면 폭에 맞춰 줄을 나눔. 낱말이 중간에 끊기지 않고,
## sentences 를 켜면 한 줄에 들어갈 문장은 통째로 다음 줄로 넘김. (*강조* 표시는 폭에서 뺌)
func wrap(text: String, width: float, size: int, sentences := false) -> String:
	var out: PackedStringArray = []
	for para in text.split("\n"):
		out.append(_wrap_line(para, width, size, sentences))
	return "\n".join(out)


## 도트가 또렷한 크기: 본문 24 (Galmuri11 × 2), 작은 글씨 20 (Galmuri9 × 2)
func font_of(size: int) -> Font:
	return small if size <= 20 else font


func _w(s: String, size: int) -> float:
	return font_of(size).get_string_size(s.replace("*", ""), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _wrap_line(text: String, width: float, size: int, sentences: bool) -> String:
	var res := ""
	var line := ""
	var chunks: Array[String] = [text]
	if sentences:
		chunks = _sentences(text)
	for ch in chunks:
		if line != "" and _w(ch, size) <= width and _w(line + " " + ch, size) > width:
			res += line + "\n"
			line = ""
		for word in ch.split(" ", false):
			var t := word if line == "" else line + " " + word
			if line != "" and _w(t, size) > width:
				res += line + "\n"
				line = word
			else:
				line = t
	return res + line


func _sentences(text: String) -> Array[String]:
	var out: Array[String] = []
	var st := 0
	var i := 0
	while i < text.length():
		if text[i] in ".!?…~":
			var j := i + 1
			while j < text.length() and text[j] in ".!?…~'\"’”)」』]*":
				j += 1
			if j < text.length() and text[j] == " ":
				out.append(text.substr(st, j - st))
				st = j + 1
			i = j
		i += 1
	if st < text.length():
		out.append(text.substr(st))
	return out


## '*강조*' → 색 글씨
static func bb(text: String) -> String:
	var parts := text.replace("[", "[lb]").split("*")
	var s := ""
	for i in parts.size():
		s += "[color=#f0b860]%s[/color]" % parts[i] if i % 2 == 1 else parts[i]
	return s


static func fmt_time(sec: float) -> String:
	var m := int(sec / 60)
	return "%d시간 %d분" % [m / 60, m % 60] if m >= 60 else "%d분" % m
