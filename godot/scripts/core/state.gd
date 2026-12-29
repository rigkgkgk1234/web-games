extends Node
## 자동 로드 `State`: 이야기 상태(깃발 · 물건 · 일행)와 저장 · 설정.

const SAVE := "user://save.json"
const DEFAULTS := {"music": 0.8, "sfx": 0.7, "voice": 1.0, "speed": 1, "shake": true, "full": false, "diff": "normal", "wait": 1.6, "skip_all": false}

var v := {}          # 대본의 깃발과 마음 (mira · bran · serin)
var items := {}
var party: Array = []
var names: Array = []  # 기억한 이름 (재그림자가 된 사람들)
var rested := 0        # 고이 잠재운 재그림자 수
var skills := {}       # { 동료: [이야기로 얻은 기술] }
var logs: Array = []
var look := {}
var picks := {}      # { 동료: { 레벨: 고른 기술 · 특성 } }
var chapter := 0
var lv := 1
var xp := 0
var playtime := 0.0

var settings := DEFAULTS.duplicate()
var read := {}       # 이미 본 대사
var seen := {}       # 이미 본 안내, 이겨 본 전투 연습 ("won_전투")
var auto = null      # 이어하기 지점
var chapters := {}   # 지나온 장의 처음 { "장": 이어하기 지점 } (장 선택 · 엔딩을 본 뒤 돌아갈 곳)
var slots := {}      # 직접 저장한 기록 { "1" ~ "5": 이어하기 지점 }
var endings := {}    # 본 엔딩 { 이름: 그때까지의 플레이 시간 }
var names_seen := {} # 엔딩까지 가며 한 번이라도 들은 이름


func _ready() -> void:
	reset()
	for path in [SAVE, SAVE + ".bak"]:   # 저장 파일이 망가졌으면 그 앞의 것
		var j = _parse(path)
		if j is Dictionary:
			var old = _dict(j, "settings")
			for k in DEFAULTS:
				if _same(old.get(k), DEFAULTS[k]):
					settings[k] = old[k]
			settings.speed = clampi(int(settings.speed), 0, 3)
			if settings.diff not in ["story", "normal", "hard"]:
				settings.diff = DEFAULTS.diff
			read = _dict(j, "read")
			seen = _dict(j, "seen")
			auto = j.get("auto") if _point_ok(j.get("auto")) else null
			chapters = _points(_dict(j, "chapters"), 0, 5)
			old = j.get("chapter_auto")   # 예전 저장: 지금 장의 처음만 있음
			if _point_ok(old) and chapters.is_empty():
				chapters[str(int(old.state.chapter))] = old
			slots = _points(_dict(j, "slots"), 1, 5)
			endings = _dict(j, "endings")
			names_seen = _dict(j, "names_seen")
			# 예전 저장에는 이긴 기록이 없으므로, 그 전투 뒤에 나오는 것을 보았는지로 앎
			var past: bool = seen.has("timed") or read.keys().any(func(k): return k.begins_with("ch1"))
			if past or seen.has("mira"):
				seen.won_tut1 = 1
			if past:
				seen.won_tut2 = 1
			break


# ───── 망가진 값 거르기: 이상한 것만 버리고 나머지는 살림 ─────
func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) or a is float and b is int


func _dict(j: Dictionary, k: String) -> Dictionary:
	return j[k] if j.get(k) is Dictionary else {}


func _points(d: Dictionary, lo: int, hi: int) -> Dictionary:
	var out := {}
	for k: String in d:
		if k.is_valid_int() and int(k) >= lo and int(k) <= hi and _point_ok(d[k]):
			out[k] = d[k]
	return out


## 이어할 수 있는 지점인지 (없는 장소 · 동료 · 레벨이 들어 있으면 버림)
func _point_ok(p: Variant) -> bool:
	if not p is Dictionary or not p.get("state") is Dictionary:
		return false
	var s: Dictionary = p.state
	var now := snapshot()
	for k in now:
		if s.has(k) and not _same(s[k], now[k]):
			return false
	if not s.get("party", party).all(func(id): return DB.d.heroes.has(id)):
		return false
	if int(s.get("chapter", 0)) not in range(6) or int(s.get("lv", 1)) not in range(1, max_lv() + 1):
		return false
	if p.get("kind") == "explore":
		return p.get("x") is float and p.get("face") is float and p.get("stage") is String and ResourceLoader.exists("res://scenes/stages/%s.tscn" % p.stage)
	return p.get("pos") is Array and not p.pos.is_empty() and p.get("at") is String and p.pos.all(func(f): return f is Dictionary and f.get("b") is String and f.get("i") is float)


func _parse(path: String) -> Variant:
	var json := JSON.new()
	if FileAccess.file_exists(path) and json.parse(FileAccess.get_file_as_string(path)) == OK:
		return json.data
	return null


## 쓰는 도중에 꺼져도 저장이 날아가지 않게: 옆에 다 쓴 다음 바꿔 넣고, 앞의 것은 .bak 으로 남김
func write() -> void:
	var f := FileAccess.open(SAVE + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	var ok := f.store_string(JSON.stringify({"settings": settings, "read": read, "seen": seen, "auto": auto, "chapters": chapters, "slots": slots, "endings": endings, "names_seen": names_seen}))
	f.close()
	if ok:
		var d := DirAccess.open("user://")
		if d.file_exists(SAVE):
			d.rename(SAVE, SAVE + ".bak")
		d.rename(SAVE + ".tmp", SAVE)


func reset() -> void:
	v = {"mira": 3, "bran": 3, "serin": 0}
	items = {"herb": 2, "oil": 1}
	party = ["ian"]
	names = []
	rested = 0
	skills = {}
	logs = []
	look = {"mira": "mira0"}
	picks = {}
	chapter = 0
	lv = 1
	xp = 0
	playtime = 0.0


func snapshot() -> Dictionary:
	return {"v": v, "items": items, "party": party, "names": names, "rested": rested, "skills": skills, "logs": logs, "look": look, "picks": picks, "chapter": chapter, "lv": lv, "xp": xp, "playtime": playtime}.duplicate(true)


func restore(s: Dictionary) -> void:
	reset()
	for k in s:
		set(k, s[k].duplicate(true) if s[k] is Dictionary or s[k] is Array else s[k])
	chapter = int(chapter)
	lv = int(lv)
	xp = int(xp)


# ───── 대본에서 쓰는 이름 풀이 ─────
func val(id: String) -> Variant:
	if id == "names":
		return names.size()
	if id == "rested":
		return rested
	if id == "ch":
		return chapter
	if id.begins_with("n_"):
		return id.substr(2) in names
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
	while lv < max_lv() and xp >= DB.d.xp_at[lv + 1]:
		lv += 1
	if lv == max_lv():
		xp = mini(xp, int(DB.d.xp_at[lv]))


func max_lv() -> int:
	return DB.d.xp_at.size() - 1


## 장마다 정해진 가장 낮은 레벨 (너무 약한 채로 다음 장에 가지 않게)
func sync_floor() -> void:
	lv = maxi(lv, int(DB.d.lv_floor[mini(chapter, DB.d.lv_floor.size() - 1)]))
	xp = maxi(xp, int(DB.d.xp_at[lv]))


## 아직 고르지 않은 갈래 [레벨, 가, 나]
func pending(id: String) -> Array:
	return DB.d.tree.get(id, []).filter(func(t): return t[0] <= lv and not picks.get(id, {}).has(str(int(t[0]))))


## 고를 것이 남은 동료
func pending_heroes(list: Array = party) -> Array:
	return list.filter(func(id): return not pending(id).is_empty())


## 어떤 기술을 강하게 하는 특성은 그 기술을 배웠을 때만 고를 수 있음
func can_pick(id: String, choice: String) -> bool:
	var needs: Array = DB.d.traits.get(choice, {}).get("needs", [])
	return needs.is_empty() or needs.any(func(s): return s in picks.get(id, {}).values())


func pick(id: String, level: int, choice: String) -> void:
	if not can_pick(id, choice):   # 고를 수 없는 것이면 다른 쪽
		for t in DB.d.tree[id]:
			if int(t[0]) == level:
				choice = t[2] if t[1] == choice else t[1]
	picks.get_or_add(id, {})[str(level)] = choice
