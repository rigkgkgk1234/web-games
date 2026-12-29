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
	if FileAccess.file_exists(SAVE):
		var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
		if j is Dictionary:
			settings.merge(j.get("settings", {}), true)
			read = j.get("read", {})
			seen = j.get("seen", {})
			auto = j.get("auto")
			chapters = j.get("chapters", {})
			var old = j.get("chapter_auto")   # 예전 저장: 지금 장의 처음만 있음
			if old and chapters.is_empty():
				chapters[str(int(old.state.chapter))] = old
			slots = j.get("slots", {})
			endings = j.get("endings", {})
			names_seen = j.get("names_seen", {})
			# 예전 저장에는 이긴 기록이 없으므로, 그 전투 뒤에 나오는 것을 보았는지로 앎
			var past: bool = seen.has("timed") or read.keys().any(func(k): return k.begins_with("ch1"))
			if past or seen.has("mira"):
				seen.won_tut1 = 1
			if past:
				seen.won_tut2 = 1


func write() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"settings": settings, "read": read, "seen": seen, "auto": auto, "chapters": chapters, "slots": slots, "endings": endings, "names_seen": names_seen}))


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
