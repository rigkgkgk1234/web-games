extends Node
## 자동 로드 `State`: 이야기 상태(깃발 · 물건 · 일행)와 저장 · 설정.

const SAVE := "user://save.json"
const DEFAULTS := {"music": 0.8, "sfx": 0.7, "voice": 1.0, "speed": 1, "shake": true, "full": false, "diff": "normal"}

var v := {}          # 대본의 깃발과 마음 (mira · bran)
var items := {}
var party: Array = []
var logs: Array = []
var look := {}
var picks := {}      # { 동료: { 레벨: 고른 기술 } }
var chapter := 0
var lv := 1
var xp := 0
var playtime := 0.0

var settings := DEFAULTS.duplicate()
var read := {}       # 이미 본 대사
var seen := {}       # 이미 본 안내
var auto = null      # 이어하기 지점


func _ready() -> void:
	reset()
	if FileAccess.file_exists(SAVE):
		var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
		if j is Dictionary:
			settings.merge(j.get("settings", {}), true)
			read = j.get("read", {})
			seen = j.get("seen", {})
			auto = j.get("auto")


func write() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"settings": settings, "read": read, "seen": seen, "auto": auto}))


func reset() -> void:
	v = {"mira": 3, "bran": 3}
	items = {"herb": 2, "oil": 1}
	party = ["ian"]
	logs = []
	look = {"mira": "mira0"}
	picks = {}
	chapter = 0
	lv = 1
	xp = 0
	playtime = 0.0


func snapshot() -> Dictionary:
	return {"v": v, "items": items, "party": party, "logs": logs, "look": look, "picks": picks, "chapter": chapter, "lv": lv, "xp": xp, "playtime": playtime}.duplicate(true)


func restore(s: Dictionary) -> void:
	reset()
	for k in s:
		set(k, s[k].duplicate(true) if s[k] is Dictionary or s[k] is Array else s[k])
	chapter = int(chapter)
	lv = int(lv)
	xp = int(xp)


# ───── 대본에서 쓰는 이름 풀이 ─────
func val(id: String) -> Variant:
	if id.begins_with("p_"):
		return id.substr(2) in party
	if id.begins_with("i_"):
		return items.get(id.substr(2), 0)
	return v.get(id, 0)


func add(id: String, n: float) -> void:
	v[id] = float(v.get(id, 0)) + n
	if DB.d.trust.has(id):
		v[id] = clampf(v[id], 0, 10)


func item(id: String, n: int) -> void:
	items[id] = maxi(0, int(items.get(id, 0)) + n)
	if items[id] == 0:
		items.erase(id)


# ───── 파티 레벨 ─────
func gain_xp(n: int) -> void:
	xp += n
	while lv < DB.d.xp_at.size() - 1 and xp >= DB.d.xp_at[lv + 1]:
		lv += 1


## 아직 고르지 않은 갈래 [레벨, 가, 나]
func pending(id: String) -> Array:
	return DB.d.tree.get(id, []).filter(func(t): return t[0] <= lv and not picks.get(id, {}).has(str(int(t[0]))))


func pick(id: String, level: int, choice: String) -> void:
	picks.get_or_add(id, {})[str(level)] = choice
