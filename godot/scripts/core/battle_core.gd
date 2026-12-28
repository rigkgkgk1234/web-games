class_name BattleCore
extends RefCounted
## 전투 규칙 (화면과 분리). 웹판 js/battle_core.js 와 똑같이 움직입니다 — 뒤 장의 기술 · 적 · 상태까지 모두 들어 있습니다.
## 행동 순서는 속도에 따른 타임라인. 적은 다음 행동(의도)을 미리 드러냅니다.
## '빛'은 일행이 함께 쓰고, '재'는 재그림자에게 맞으면 쌓여 가득 차면 잠식됩니다.
## 일어난 일은 사건 목록(ev)으로 돌려주고, 화면(battle_view)이 차례로 보여 줍니다.

const DIFF := {
	"story": {"hp": 0.58, "atk": 0.6, "light": 2, "crit": 0.12},
	"normal": {"hp": 1.0, "atk": 1.0, "light": 0, "crit": 0.08},
	"hard": {"hp": 1.28, "atk": 1.2, "light": -1, "crit": 0.06},
}
# 장마다 적의 공격력 · 체력 보정
const ENEMY_ATK := [1.0, 1.426, 1.445, 1.376, 1.166, 1.0]
const ENEMY_HP := [1.0, 1.38, 1.333, 1.28, 1.116, 0.97]
const MAX_FIELD := 5


class Unit extends RefCounted:
	var uid := 0        # units 안의 자리와 같음
	var hero := true
	var id := ""        # 동료 id 또는 적 종류
	var name := ""
	var tag := ""       # 같은 적이 여럿이면 A, B …
	var look := ""
	var mon := false    # 괴물 그림을 쓰는 적
	var row := 0
	var max_hp := 1
	var hp := 1
	var atk := 0.0
	var def := 0.0
	var spd := 1.0
	var ct := 0.0       # 다음 차례까지 남은 시간
	var shade := false
	var boss := false
	var big := false
	var huge := false
	var untouchable := false
	var channel := false   # 이름을 부르는 중 (늘 저절로 행동)
	var ash := 0
	var ash_max := 5
	var skills: Array = []
	var ai: Array = []
	var pattern: Array = []
	var pi := 0
	var summon := "shade"
	var intent := {}    # { act: 행동 id, target: Unit }
	var last := ""
	var dead := false
	var yielded := false
	var rested := false
	var shield_used := false
	## 걸려 있는 상태. 차례 수: taunt atkUp defUp vuln weak endure ashGuard stun · 켜짐: guard wall bulwark hidden
	## 그 밖: shield(막는 양) counter(배율) ambush(배율) rage(쌓인 수) poison · burn {dmg, t} evade · dr · regen {p, t}
	## protectedBy(지켜 주는 동료의 uid) protecting([uid])
	var st := {}
	var tr := {}        # 고른 특성을 더한 값

	func label() -> String:
		return name + " " + tag if tag != "" else name

	func period() -> float:
		return 1000.0 / spd

	func ratio() -> float:
		return float(hp) / max_hp

	func trait_of(k: String) -> float:
		return tr.get(k, 0.0)


var def: Dictionary
var rng: Callable       # 0 ~ 1
var diff: Dictionary
var units: Array[Unit] = []
var light := 3
var items := {}
var used := {}
var outcome := ""
var time := 0.0
var round_no := 1
var rested := 0         # 고이 잠재운 재그림자 수
var calls := 0
var names := 0          # 기억한 이름 수 (마지막 전투)
var max_field := MAX_FIELD
var e_atk := 1.0
var e_hp := 1.0
var pending_say := []   # 전투가 시작되자마자 나오는 대사
var _fired := {}


## o: diff · chapter · items · skills(이야기로 얻은 기술) · lv · picks · looks · charm · assist(진 횟수) · names · mira_weak
func _init(definition: Dictionary, party_ids: Array, o: Dictionary, random: Callable = randf) -> void:
	def = definition
	rng = random
	diff = DIFF["normal" if def.has("tutorial") else o.get("diff", "normal")]
	light = clampi(int(def.get("light", 3)) + diff.light, 0, 10)
	items = o.get("items", {}).duplicate()
	names = o.get("names", 0)
	var ch := mini(5, o.get("chapter", 0))
	for id in party_ids:
		if id not in def.get("bench", []):
			_add_hero(id, ch, o)
	# 기도: 전투가 시작될 때 동료 모두 작은 장막
	var pray := 0.0
	for u in units:
		pray = maxf(pray, u.trait_of("pray"))
	if pray > 0:
		for u in units:
			_shield(u, roundi(u.max_hp * pray))
	# 일행 수에 따른 보정 (편성이 정해진 전투는 빼고)
	var n := units.size()
	var fixed := def.has("party")
	e_atk = ENEMY_ATK[ch] * diff.atk * (1.0 if fixed else 0.82 + 0.05 * n)
	if o.get("assist", 0) > 0:
		e_atk *= maxf(0.7, 1.0 - 0.1 * o.assist)   # 질 때마다 적이 조금씩 약해짐
	e_hp = ENEMY_HP[ch] * diff.hp * (1.0 if fixed else 0.62 + 0.1 * n)
	if def.has("channel"):
		e_atk *= maxf(0.55, 1.0 - 0.05 * names)
		max_field = mini(MAX_FIELD, n + 2)
	for k in def.get("fewer", {}).get(str(n), def.enemies):
		_add_enemy(k)
	for u in units:
		u.ct = u.period() * (0.3 + rng.call() * 0.25 if u.hero else 0.4 + rng.call() * 0.4)
	for u in party():
		if u.trait_of("van"):   # 선봉
			u.ct *= 0.3
	for u in enemies():
		_choose_intent(u)
	_says(func(e): return e.at == "start", pending_say)


# ───── 구성 ─────
## 고른 갈래 가운데 지금 레벨까지의 것
static func picks_of(id: String, picks: Dictionary, lv := 99) -> Array:
	var out := []
	for t in DB.d.tree.get(id, []):
		var k = picks.get(id, {}).get(str(int(t[0])))
		if t[0] <= lv and k != null and k in [t[1], t[2]]:
			out.append(k)
	return out


static func skills_of(id: String, ch: int, picks: Dictionary, lv := 99, extra: Array = []) -> Array:
	var out := []
	for s in DB.d.base_skills[id]:
		if s[0] <= ch:
			out.append(s[1])
	for k in picks_of(id, picks, lv) + extra:
		if DB.d.skills.has(k) and k not in out:
			out.append(k)
	return out


static func traits_of(id: String, picks: Dictionary, lv := 99) -> Dictionary:
	var out := {"skillMul": {}}
	for k in picks_of(id, picks, lv):
		var T: Dictionary = DB.d.traits.get(k, {})
		for x in T:
			if x == "skillMul":
				for sk in T[x]:
					out.skillMul[sk] = out.skillMul.get(sk, 0.0) + T[x][sk]
			elif x not in ["name", "desc", "needs"]:
				out[x] = out.get(x, 0.0) + T[x]
	return out


func _add_hero(id: String, ch: int, o: Dictionary) -> void:
	var H: Dictionary = DB.d.heroes[id]
	var lv: int = o.get("lv", 1)
	var lvl := (lv - 1) * 0.625
	var u := Unit.new()
	u.uid = units.size()
	u.id = id
	u.name = H.name
	u.look = o.get("looks", {}).get(id, id)
	u.row = int(H.row)
	u.tr = traits_of(id, o.get("picks", {}), lv)
	u.max_hp = roundi((H.hp[0] + H.hp[1] * lvl) * (1.0 + u.trait_of("hp")))
	if id == "mira" and o.get("mira_weak", false):
		u.max_hp = roundi(u.max_hp * 0.7)
	u.hp = u.max_hp
	u.atk = (H.atk[0] + H.atk[1] * lvl) * (1.0 + u.trait_of("atk"))
	u.def = (H.def[0] + H.def[1] * lvl) * (1.0 + u.trait_of("def"))
	u.spd = H.spd * (1.0 + u.trait_of("spd"))
	u.ash_max = 6 if o.get("charm", false) else 5
	u.channel = def.get("channel", "") == id
	u.skills = skills_of(id, ch, o.get("picks", {}), lv, o.get("skills", {}).get(id, []))
	units.append(u)


func _add_enemy(key: String) -> Unit:
	var E: Dictionary = DB.d.enemies[key]
	var u := Unit.new()
	u.uid = units.size()
	u.hero = false
	u.id = key
	u.name = E.name
	u.mon = E.has("art")
	u.look = E.get("art", E.get("look", ""))
	u.untouchable = E.get("untouchable", false)
	u.max_hp = roundi(E.hp * (1.0 if u.untouchable else e_hp))
	u.hp = u.max_hp
	u.atk = E.atk * e_atk
	u.def = E.def
	u.spd = E.spd
	u.shade = E.get("shade", false)
	u.boss = E.get("boss", false)
	u.big = E.get("big", false)
	u.huge = E.get("huge", false)
	u.ai = E.get("ai", [])
	u.pattern = E.get("pattern", [])
	u.summon = E.get("summon", "shade")
	u.tr = {"skillMul": {}}
	if not u.boss:
		var same := units.filter(func(x): return x.id == key)
		if same.size() == 1 and same[0].tag == "":
			same[0].tag = "A"
		if same.size() > 0:
			u.tag = "ABCDEFGHIJKLMN"[mini(13, same.size())]
	units.append(u)
	return u


func _spawn(key: String, ev: Array) -> void:
	var u := _add_enemy(key)
	u.ct = u.period() * (0.6 + rng.call() * 0.4)
	_choose_intent(u)
	ev.append({"t": "spawn", "u": u})


func party() -> Array[Unit]:
	return units.filter(func(u): return u.hero and not u.dead)


func enemies() -> Array[Unit]:
	return units.filter(func(u): return not u.hero and not u.dead)


## 노릴 수 있는 적
func targetable() -> Array[Unit]:
	return units.filter(func(u): return not u.hero and not u.dead and not u.untouchable)


## 쓰러진 동료
func fallen() -> Array[Unit]:
	return units.filter(func(u): return u.hero and u.dead and not u.channel)


# ───── 차례 ─────
func _first(ct: Dictionary) -> Unit:
	var best: Unit = null
	for u in ct:
		if best == null or ct[u] < ct[best] or (ct[u] == ct[best] and u.hero):   # 똑같이 돌아왔으면 동료가 먼저, 동료끼리는 뒤에 선 쪽이 먼저
			best = u
	return best


func _cts() -> Dictionary:
	var ct := {}
	for u in units:
		if not u.dead:
			ct[u] = u.ct
	return ct


func timeline(n := 8) -> Array[Unit]:
	var ct := _cts()
	var out: Array[Unit] = []
	while out.size() < n and not ct.is_empty():
		var u := _first(ct)
		out.append(u)
		var t: float = ct[u]
		for x in ct:
			ct[x] -= t
		ct[u] = u.period()
	return out


## 다음 차례인 쪽을 돌려줌: { u, ev, skip }  (u 가 없으면 그 사이 쓰러졌거나 전투가 끝난 것)
func next_turn() -> Dictionary:
	var ev := []
	var ct := _cts()
	var u := _first(ct)
	var t := maxf(0.0, u.ct)
	for x in ct:
		x.ct -= t
	time += t
	# 라운드가 지남: 버티기 · 증원 · 대사
	var now := int(time / 100) + 1
	while round_no < now:
		round_no += 1
		ev.append({"t": "round", "n": round_no})
		if def.has("survive") and round_no > def.survive:
			outcome = "win"
			ev.append({"t": "survived"})
			return {"u": null, "ev": ev, "skip": true}
		for k in def.get("waves", {}).get(str(round_no - 1), []):
			if targetable().size() < max_field:
				_spawn(k, ev)
		_says(func(e): return e.at == "round" and e.n == round_no, ev)
	u.ct = u.period()
	# 차례가 시작될 때 풀리는 상태
	var st := u.st
	for i in st.get("protecting", []):
		if units[i].st.get("protectedBy", -1) == u.uid:
			units[i].st.erase("protectedBy")
	for k in ["guard", "wall", "protecting", "bulwark", "counter", "hidden"]:
		st.erase(k)
	for k in ["taunt", "atkUp", "vuln", "weak", "endure", "defUp", "ashGuard"]:
		if st.has(k):
			st[k] -= 1
			if st[k] <= 0:
				st.erase(k)
	for k in ["evade", "dr"]:
		_tick(st, k)
	if st.has("regen"):
		var before := u.hp
		var e := []
		_heal(u, u.max_hp * st.regen.p, e)
		if u.hp > before:
			ev.append_array(e)
		_tick(st, "regen")
	if u.trait_of("shake") > 0 and u.ash > 0 and rng.call() < u.trait_of("shake"):   # 재 털기
		_cleanse(u, 1, ev)
	for k in ["poison", "burn"]:
		if not st.has(k):
			continue
		var e := _damage(null, u, maxi(1, roundi(st[k].dmg)))
		e[k] = true
		ev.append(e)
		_tick(st, k)
		if u.dead:
			_check(ev)
			return {"u": null, "ev": ev, "skip": true}
	if st.get("stun", 0) > 0:
		st.stun -= 1
		ev.append({"t": "stunned", "u": u})
		if not u.hero:
			_choose_intent(u)   # 기절하면 준비하던 행동을 잃음
		return {"u": u, "ev": ev, "skip": true}
	return {"u": u, "ev": ev, "skip": false}


func _tick(st: Dictionary, k: String) -> void:
	if st.has(k):
		st[k].t -= 1
		if st[k].t <= 0:
			st.erase(k)


## 전투 중 대사 (한 번씩만)
func _says(test: Callable, ev: Array) -> void:
	var L: Array = def.get("events", [])
	for i in L.size():
		if not _fired.has(i) and test.call(L[i]):
			_fired[i] = true
			ev.append({"t": "say", "lines": L[i].say})


# ───── 피해 · 회복 ─────
func _shield(u: Unit, n: int) -> void:
	u.st.shield = u.st.get("shield", 0) + n


func _hit(src: Unit, tgt: Unit, power: float, pierce := false, sure_crit := false) -> Dictionary:
	if tgt.dead:
		return {"t": "miss", "u": tgt, "src": src}
	if tgt.untouchable:
		var im := _event(src, tgt, 0, 0)
		im.immune = true
		return im
	var evd: float = (tgt.st.evade.p if tgt.st.has("evade") else 0.0) + tgt.trait_of("evade")
	if evd > 0 and rng.call() < evd:
		return {"t": "miss", "u": tgt, "src": src}
	var atk := src.atk * (1.3 if src.st.has("atkUp") else 1.0) * (0.75 if src.st.has("weak") else 1.0)
	if src.trait_of("lowAtk") and src.ratio() <= 0.5:
		atk *= 1.0 + src.trait_of("lowAtk")
	atk *= 1.0 + src.trait_of("rage") * src.st.get("rage", 0)
	var dmg: float = atk * power * (0.92 + rng.call() * 0.16) - (0.0 if pierce else tgt.def * 0.5)
	var crit := false
	if src.hero and (sure_crit or rng.call() < diff.crit + src.trait_of("crit")):
		crit = true
		dmg *= 1.5 + src.trait_of("critDmg")
	var ts := tgt.st
	if ts.has("guard"):
		dmg *= 0.5
	if tgt.hero:
		dmg *= _wall()
	if ts.has("vuln"):
		dmg *= 1.3
	if ts.has("defUp"):
		dmg *= 0.8
	if ts.has("bulwark"):
		dmg *= 0.6
	if ts.has("dr"):
		dmg *= 1.0 - ts.dr.p
	if tgt.trait_of("keeper") and (ts.has("protecting") or ts.has("bulwark")):
		dmg *= 1.0 - tgt.trait_of("keeper")
	var n := maxi(1, roundi(dmg))
	# 마지막 방패: 동료가 쓰러질 공격을 전투마다 한 번 대신 받음
	var saved: Unit = null
	if tgt.hero and n >= tgt.hp + ts.get("shield", 0) and not ts.has("endure"):
		for g in party():
			if g != tgt and g.trait_of("lastShield") and not g.shield_used:
				g.shield_used = true
				saved = tgt
				tgt = g
				break
	var e := _damage(src, tgt, n)
	e.crit = crit
	e.saved = saved
	if tgt.trait_of("rage") and not tgt.dead and not src.hero:   # 분노
		tgt.st.rage = mini(3, tgt.st.get("rage", 0) + 1)
	return e


# 방패벽이 남기는 피해 비율
func _wall() -> float:
	var on := party().filter(func(p): return p.st.has("wall"))
	if on.is_empty():
		return 1.0
	return 0.6 - on.map(func(p): return p.trait_of("wallPlus")).max()


func _event(src: Unit, tgt: Unit, dmg: int, absorbed: int) -> Dictionary:
	return {"t": "hit", "u": tgt, "src": src, "dmg": dmg, "absorbed": absorbed, "hp": tgt.hp, "sh": tgt.st.get("shield", 0), "died": tgt.dead,
		"crit": false, "burst": false, "poison": false, "burn": false, "ash": false, "immune": false, "saved": null}


func _damage(src: Unit, tgt: Unit, dmg: int) -> Dictionary:
	var absorbed := 0
	if tgt.st.get("shield", 0) > 0:
		absorbed = mini(tgt.st.shield, dmg)
		tgt.st.shield -= absorbed
		dmg -= absorbed
		if tgt.st.shield <= 0:
			tgt.st.erase("shield")
	# 일정 체력에서 물러나는 상대는 한 번에 큰 피해를 받아도 쓰러지지 않고 무릎을 꿇음 · 불굴: 체력 1로 버팀
	if dmg >= tgt.hp and (def.get("endAt", {}).get("id", "") == tgt.id or tgt.st.has("endure")):
		dmg = maxi(0, tgt.hp - 1)
	tgt.hp = maxi(0, tgt.hp - dmg)
	if tgt.hp == 0:
		tgt.dead = true
		tgt.st = {}
		tgt.ash = 0
		for x in units:
			if x.st.get("protectedBy", -1) == tgt.uid:
				x.st.erase("protectedBy")
	return _event(src, tgt, dmg, absorbed)


func _heal(u: Unit, n: float, ev: Array) -> void:
	if u.dead or n <= 0:
		return
	var before := u.hp
	u.hp = mini(u.max_hp, u.hp + roundi(n))
	ev.append({"t": "heal", "u": u, "n": u.hp - before, "hp": u.hp})


func _add_ash(u: Unit, n: int, ev: Array) -> void:
	if u.dead or not u.hero or n <= 0:
		return
	if u.st.has("ashGuard") or u.trait_of("guardAsh") and u.st.has("guard"):
		ev.append({"t": "status", "u": u, "text": "재 막음"})
		return
	u.ash += n
	if u.ash >= u.ash_max:
		u.ash = 0
		ev.append({"t": "consume", "u": u})
		var e := _damage(null, u, roundi(u.max_hp * 0.2))
		e.ash = true
		ev.append(e)
		if not u.dead:
			_stun(u, 1)
	else:
		ev.append({"t": "ash", "u": u, "n": u.ash})


func _stun(u: Unit, n: int) -> void:
	u.st.stun = maxi(u.st.get("stun", 0), n)


func _cleanse(u: Unit, n: int, ev: Array) -> void:
	if u.ash > 0 and n > 0:
		u.ash = maxi(0, u.ash - n)
		ev.append({"t": "cleanse", "u": u, "n": u.ash})


func _gain(n: int, ev: Array) -> void:
	var b := light
	light = clampi(light + n, 0, 10)
	if light != b:
		ev.append({"t": "light", "n": light - b})


func _delay(u: Unit, n: float, ev: Array) -> void:
	u.ct += n
	ev.append({"t": "delay", "u": u})


func _status(u: Unit, text: String, ev: Array, all := false) -> void:
	ev.append({"t": "status", "u": u, "text": text, "all": all})


func _check(ev: Array) -> void:
	if outcome != "":
		return
	for u in enemies():
		_says(func(e): return e.at == "hp" and e.id == u.id and u.ratio() <= e.below, ev)
	var P := party()
	if P.is_empty():
		outcome = "lose"
	elif def.has("protect") and not P.any(func(u): return u.id == def.protect):
		outcome = "lose"
		ev.append({"t": "protectFail"})
	elif def.has("endAt"):
		for u in units:
			if u.id == def.endAt.id and (u.dead or u.ratio() <= def.endAt.hp):
				outcome = "win"
				u.yielded = true
				ev.append({"t": "yield", "u": u})
				break
	if outcome == "" and targetable().is_empty():
		var more: bool = def.get("waves", {}).keys().any(func(r): return int(r) + 1 > round_no)
		if not def.has("survive") or not more:
			outcome = "win"


# ───── 적 ─────
func act_of(e: Unit) -> Dictionary:
	return DB.d.acts[e.intent.act]


# 한 사람만 노리는 행동인지
static func _single(A: Dictionary) -> bool:
	return A.kind == "atk" or A.kind == "heavy" and not A.get("aoe", false)


func _taunter(P: Array[Unit]) -> Unit:
	for u in P:
		if u.st.has("taunt"):
			return u
	return null


func _pick_target(A: Dictionary) -> Unit:
	var P := party()
	if P.is_empty():
		return null
	if P.any(func(u): return not u.st.has("hidden")):   # 숨은 동료는 노리지 않음
		P = P.filter(func(u): return not u.st.has("hidden"))
	var t := _taunter(P)
	if t:
		return t
	match A.get("prefer", ""):
		"mira":
			for u in P:
				if u.id == "mira":
					return u
		"low":
			return _min_by(P, func(u): return u.ratio())
		"high":
			return _min_by(P, func(u): return -u.hp)
		"back":
			return _min_by(P, func(u): return -u.row)
	# 앞줄일수록 잘 노려짐
	var total := 0.0
	for u in P:
		total += 1.0 + (4 - u.row) * 0.2
	var r: float = rng.call() * total
	for u in P:
		r -= 1.0 + (4 - u.row) * 0.2
		if r <= 0:
			return u
	return P.back()


func _choose_intent(e: Unit) -> void:
	var key := ""
	var A: Dictionary
	if e.pattern:
		key = e.pattern[e.pi % e.pattern.size()]
		e.pi += 1
	else:
		for i in 6:
			key = e.ai[int(rng.call() * e.ai.size())]
			A = DB.d.acts[key]
			if A.kind in ["buff", "def"] and e.last == key:
				continue
			if A.kind == "buff" and A.has("buff") and enemies().all(func(x): return x.st.has("atkUp")):
				continue
			break
	A = DB.d.acts[key]
	if A.kind == "summon" and targetable().size() >= MAX_FIELD:
		key = "smother"
		A = DB.d.acts[key]
	e.last = key
	e.intent = {"act": key, "target": _pick_target(A) if _single(A) else null}


func _retarget() -> void:
	for e in enemies():
		if e.intent.is_empty() or not _single(act_of(e)):
			continue
		var t := _taunter(party())
		if t:
			e.intent.target = t
		elif e.intent.target == null or e.intent.target.dead or e.intent.target.st.has("hidden"):
			e.intent.target = _pick_target(act_of(e))


func enemy_act(e: Unit) -> Array:
	var ev := []
	_retarget()
	var A := act_of(e)
	ev.append({"t": "act", "u": e, "name": A.name, "kind": A.kind, "aoe": not _single(A)})
	match A.kind:
		"atk", "heavy", "aoe":
			if _single(A):
				var t: Unit = e.intent.target
				if t == null or t.dead:
					t = _pick_target(A)
				for i in int(A.get("hits", 1)):
					if t and not t.dead:
						_enemy_strike(e, t, A, ev)
			else:
				for t in party():
					_enemy_strike(e, t, A, ev)
		"buff":
			if A.has("buff"):
				for x in enemies() if A.get("all", false) else [e]:
					x.st.atkUp = int(A.get("turns", 2))
				_status(e, "공격력 상승", ev, A.get("all", false))
			if A.has("evadeSelf"):
				e.st.evade = {"p": A.evadeSelf[0], "t": A.evadeSelf[1]}
				_status(e, "회피 상승", ev)
		"def":
			e.st.guard = true
			if A.has("shieldAll"):
				for x in enemies():
					_shield(x, roundi(x.max_hp * A.shieldAll))
					ev.append({"t": "shield", "u": x, "sh": x.st.shield})
			else:
				_status(e, "방어 태세", ev)
		"heal":
			_heal(e, e.max_hp * A.heal, ev)
			_gain(-2, ev)
		"summon":
			for i in int(A.get("n", 1)):
				if targetable().size() < max_field:
					_spawn(e.summon, ev)
		_:
			_status(e, A.name, ev)
	if not e.dead:
		_choose_intent(e)
	_check(ev)
	return ev


func _enemy_strike(e: Unit, t: Unit, A: Dictionary, ev: Array) -> void:
	if t.st.has("protectedBy"):   # 수호: 지켜 주는 동료가 대신 맞음
		var g := units[t.st.protectedBy]
		if not g.dead:
			ev.append({"t": "redirect", "from": t, "to": g})
			t = g
	var r := _hit(e, t, A.pow)
	ev.append(r)
	if r.t != "hit":
		return
	if not t.dead:
		_add_ash(t, int(A.get("ash", 0)), ev)
		for k in ["bleed", "poison"]:
			if A.has(k):
				t.st.poison = {"dmg": e.atk * A[k][0], "t": A[k][1]}
		if A.has("stun") and not t.dead:
			_stun(t, int(A.stun))
		if A.has("delay"):
			_delay(t, A.delay, ev)
		if A.has("vuln"):
			t.st.vuln = int(A.vuln)
	if not t.dead and t.st.has("counter") and not e.dead:   # 반격 태세
		_status(t, "반격", ev)
		ev.append(_hit(t, e, t.st.counter))
	if A.has("drain") and not e.dead:
		var x := []
		_heal(e, r.dmg * A.drain, x)
		if x and x[0].n > 0:
			ev.append_array(x)


# ───── 일행 ─────
func can_use(u: Unit, sk: String) -> bool:
	var S: Dictionary = DB.d.skills[sk]
	if S.get("cost", 0) > light:
		return false
	if S.tgt == "fallen":
		return not fallen().is_empty()
	return not S.has("noSelf") or party().any(func(p): return p != u)


func consumables() -> Array:
	return ["herb", "tonic", "oil", "water"].filter(func(k): return items.get(k, 0) > 0)


## cmd: { skill 또는 item, target }
func hero_act(u: Unit, cmd: Dictionary) -> Array:
	var ev := []
	var tgt: Unit = cmd.get("target")
	if cmd.has("item"):
		return _use_item(u, cmd.item, tgt, ev)
	var sk: String = cmd.skill
	var S: Dictionary = DB.d.skills[sk]
	var cost := int(S.get("cost", 0))
	var focus := cost > 0 and light >= 4
	if cost:
		light -= cost
		ev.append({"t": "light", "n": -cost})
	ev.append({"t": "act", "u": u, "name": S.name, "anim": S.anim, "tgt": S.tgt})
	var T := targetable()
	var struck := false
	var delayed := false
	match S.tgt:
		"enemy":
			if tgt == null or tgt.dead or tgt.untouchable:
				tgt = T[0] if T else null
			if tgt == null:
				pass   # 칠 수 있는 적이 없음 (다음 무리를 기다리는 중)
			elif S.has("rest") and tgt.shade and not tgt.boss and tgt.ratio() <= S.rest:
				tgt.dead = true   # 고이 잠재움
				tgt.rested = true
				rested += 1
				ev.append({"t": "rest", "u": tgt})
			else:
				delayed = _strike(u, tgt, sk, S, focus, ev)
				struck = true
		"allEnemies":
			for t in T:
				if not t.dead:
					delayed = _strike(u, t, sk, S, focus, ev) or delayed
					struck = true
			if S.has("cleanseAll"):
				for p in party():
					_cleanse(p, 99, ev)
		"randomEnemies":
			for i in int(S.get("hits", 1)):
				var L := targetable()
				if L.is_empty():
					break
				_hit_once(u, L[int(rng.call() * L.size())], sk, S, focus, true, ev)
				struck = true
		"ally":
			if tgt == null or tgt.dead or S.has("noSelf") and tgt == u:
				tgt = u
				if S.has("noSelf"):
					for p in party():
						if p != u:
							tgt = p
							break
			_help(u, tgt, S, ev)
		"fallen":
			if tgt == null or not tgt.dead or not tgt.hero:
				tgt = fallen()[0] if fallen() else null
			if tgt:
				tgt.dead = false
				tgt.hp = maxi(1, roundi(tgt.max_hp * S.revive))
				tgt.st = {}
				tgt.ct = tgt.period()
				ev.append({"t": "revive", "u": tgt})
				ev.append({"t": "heal", "u": tgt, "n": tgt.hp, "hp": tgt.hp})
				_retarget()
		"self":
			_self_skill(u, S, ev)
		"allAllies":
			_help_all(u, S, ev)
	if struck:   # 그림자 일격 · 분노는 공격하면 다 씀
		if sk != "serin_shadow":
			u.st.erase("ambush")
		u.st.erase("rage")
	if delayed and party().any(func(p): return p.trait_of("delayLight") > 0):   # 기회 포착
		_gain(1, ev)
	_gain(int(S.get("gain", 0)), ev)
	if cost and u.trait_of("refund") > 0 and rng.call() < u.trait_of("refund"):   # 빛 넘침
		_gain(1, ev)
	_check(ev)
	return ev


# 적 하나에게 기술 (여러 번 치는 것까지). 차례를 늦췄으면 true
func _strike(u: Unit, t: Unit, sk: String, S: Dictionary, focus: bool, ev: Array) -> bool:
	var n := int(S.get("hits", 1))
	if sk == "serin_twin" and u.trait_of("combo") > 0 and rng.call() < u.trait_of("combo"):
		n += 1
	var delayed := false
	for i in n:
		if t.dead:
			break
		delayed = _hit_once(u, t, sk, S, focus, i == 0, ev) or delayed
	return delayed


func _hit_once(u: Unit, t: Unit, sk: String, S: Dictionary, focus: bool, first: bool, ev: Array) -> bool:
	var p: float = S.pow
	if S.has("missing"):
		p *= 1.0 + (1.0 - u.ratio()) * S.missing
	if S.has("execute") and t.ratio() <= S.execute[0]:
		p *= S.execute[1]
	if S.has("hpScale"):
		p *= maxf(0.35, u.ratio())
	p *= 1.0 + u.tr.skillMul.get(sk, 0.0)
	if t.st.get("stun", 0) > 0:
		p *= 1.0 + u.trait_of("vsStun")
	if t.ratio() <= 0.3:
		p *= 1.0 + u.trait_of("vsLow")
	if t.st.has("poison"):
		p *= 1.0 + u.trait_of("vsPoison")
	if focus:
		p *= 1.0 + u.trait_of("focus")
	if u.st.has("ambush") and sk != "serin_shadow":
		p *= u.st.ambush
	# 빛이 재로 된 적에 닿으면: 한 대 친 뒤 재가 흩뿌려지며 (배율 - 1) 만큼 한 번 더
	var ash_mul: float = S.get("vsShade", 1.0) * (1.0 + u.trait_of("vsShade")) if t.shade else 1.0
	var delayed := false
	var r := _hit(u, t, p, S.has("pierce"), S.has("sureCrit"))
	ev.append(r)
	if r.t != "hit":
		return false
	if not t.dead:
		if first and S.has("poison"):
			t.st.poison = {"dmg": u.atk * S.poison[0] * (1.0 + u.trait_of("poisonMul")), "t": S.poison[1]}
		if first and S.has("burn"):
			t.st.burn = {"dmg": u.atk * S.burn[0] * (2.0 if t.shade else 1.0), "t": S.burn[1]}
		if S.has("stun"):
			_stun(t, int(S.stun))
		if first and S.has("vuln"):
			t.st.vuln = maxi(t.st.get("vuln", 0), int(S.vuln))
		if first and S.has("dispel"):
			for k in ["atkUp", "shield", "evade", "guard"]:
				t.st.erase(k)
			_status(t, "강화 해제", ev)
		if first and S.has("delay"):
			_delay(t, S.delay, ev)
			delayed = true
	var died: bool = r.died
	if ash_mul > 1 and not r.immune and not t.dead:
		var b := _damage(u, t, maxi(1, roundi((r.dmg + r.absorbed) * (ash_mul - 1.0))))
		b.burst = true
		ev.append(b)
		died = b.died
	if died and not t.hero:
		_gain(int(u.trait_of("killLight")), ev)
		if u.trait_of("splash") > 0:   # 불꽃 번짐
			for o in targetable():
				if o != t:
					ev.append(_hit(u, o, u.trait_of("splash")))
	return delayed


func _heal_by(u: Unit, t: Unit, n: float, S: Dictionary, ev: Array) -> void:
	_heal(t, n * (1.0 + u.trait_of("healMul")), ev)
	_cleanse(t, int(S.get("cleanse", 0) + u.trait_of("cleansePlus")), ev)


# 동료 하나에게
func _help(u: Unit, t: Unit, S: Dictionary, ev: Array) -> void:
	if S.has("protect"):
		if t != u:
			t.st.protectedBy = u.uid
			u.st.protecting = [t.uid]
			_status(t, "수호받음", ev)
		u.st.guard = true
		_retarget()
	if S.has("heal"):
		_heal_by(u, t, t.max_hp * S.heal + u.atk * S.get("healAtk", 0.0), S, ev)
	elif S.has("cleanse"):
		_cleanse(t, int(S.cleanse), ev)
	if S.has("haste") and t != u:
		t.ct = minf(t.ct, 0)
		_status(t, "축복", ev)
	if S.get("buff", "") == "atk":
		t.st.atkUp = int(S.turns) + 1


# 자신에게 (방어 · 도발 · 숨기 …)
func _self_skill(u: Unit, S: Dictionary, ev: Array) -> void:
	if S.has("guard"):
		u.st.guard = true
	if S.has("taunt"):
		u.st.taunt = int(S.taunt + 1 + u.trait_of("tauntPlus"))
		_retarget()
		_status(u, "도발", ev)
	if S.has("wall"):
		u.st.wall = true
		_status(u, "방패벽", ev, true)
	if S.has("cleanseSelf"):
		_cleanse(u, int(S.cleanseSelf), ev)
	if S.has("haste"):
		u.ct *= 1.0 - S.haste
	if S.has("protectAll"):
		var ids := []
		for p in party():
			if p != u:
				p.st.protectedBy = u.uid
				ids.append(p.uid)
		u.st.protecting = ids
		u.st.bulwark = true
		_retarget()
		_status(u, "모두 지키기", ev, true)
	if S.has("dr"):
		u.st.dr = {"p": S.dr[0], "t": S.dr[1]}
		_status(u, "굳건히", ev)
	if S.has("counter"):
		u.st.counter = S.counter
		_status(u, "반격 태세", ev)
	if S.has("endure"):
		u.st.endure = int(S.endure)
		for p in party():
			p.st.defUp = int(S.partyDef)
		_status(u, "불굴", ev, true)
	if S.has("hide"):
		u.st.hidden = true
		u.st.ambush = S.ambush
		_retarget()
		_status(u, "숨음", ev)
	if S.has("cleanseSelf"):
		_status(u, "버티기", ev)
	elif S.has("guard") and not S.has("taunt") and not S.has("counter"):
		_status(u, "방어", ev)
	if S.has("channel"):   # 이름 부르기: 불러 준 이름들이 일행을 감쌈
		calls += 1
		ev.append({"t": "call", "u": u, "n": calls})
		if names:
			for p in party():
				_shield(p, roundi(p.max_hp * 0.035 * names))
				ev.append({"t": "shield", "u": p, "sh": p.st.shield})


# 동료 모두에게
func _help_all(u: Unit, S: Dictionary, ev: Array) -> void:
	var more := int(u.trait_of("smokePlus"))
	for p in party():
		if S.has("shield"):
			_shield(p, roundi((p.max_hp * S.shield + u.atk * S.get("shieldAtk", 0.0)) * (1.0 + u.trait_of("shieldMul"))))
		if S.has("evade"):
			p.st.evade = {"p": S.evade[0] + (0.1 if more else 0.0), "t": S.evade[1] + more}
		# 차례가 시작될 때 먼저 줄어드므로 +1 해야 모두가 '두 차례' 강해진 채로 행동함
		if S.get("buff", "") == "atk":
			p.st.atkUp = int(S.turns + 1 + u.trait_of("rallyPlus"))
		if S.get("buff", "") == "def":
			p.st.defUp = int(S.turns)
		if S.has("ashGuard"):
			p.st.ashGuard = int(S.ashGuard)
		if S.has("regen"):
			p.st.regen = {"p": S.regen * (1.0 + u.trait_of("healMul")), "t": 2}
		if S.has("heal"):
			_heal_by(u, p, p.max_hp * S.heal + u.atk * S.get("healAtk", 0.0), S, ev)
	var text: String = "빛의 장막" if S.has("shield") else "연막" if S.has("evade") else {"atk": "공격력 상승", "def": "방어 상승"}.get(S.get("buff", ""), S.name)
	_status(u, text, ev, true)


func _use_item(u: Unit, k: String, tgt: Unit, ev: Array) -> Array:
	items[k] -= 1
	used[k] = used.get(k, 0) + 1
	if tgt == null or tgt.dead:
		tgt = u
	ev.append({"t": "act", "u": u, "name": DB.d.items[k].name, "anim": "item", "tgt": "self"})
	match k:
		"herb":
			_heal(tgt, tgt.max_hp * 0.4, ev)
			_cleanse(tgt, 1, ev)
		"tonic":
			for p in party():
				_heal(p, p.max_hp * 0.25, ev)
		"oil":
			_gain(3, ev)
		"water":
			_cleanse(tgt, 99, ev)
			_heal(tgt, tgt.max_hp * 0.15, ev)
	_check(ev)
	return ev


# ───── 자동 전투 (그리고 검사용 시뮬레이션) ─────
static func _min_by(list: Array[Unit], key: Callable) -> Unit:
	var best: Unit = null
	for u in list:
		if best == null or key.call(u) < key.call(best):
			best = u
	return best


static func _find(list: Array[Unit], test: Callable) -> Unit:
	for u in list:
		if test.call(u):
			return u
	return null


func auto(u: Unit) -> Dictionary:
	if u.channel:
		return {"skill": "mira_call", "target": null}
	var P := party()
	var T := targetable()
	var L := light
	var has := func(s): return s in u.skills and can_use(u, s)
	var lowest := _min_by(P, func(x): return x.ratio())
	var weakest := _min_by(T, func(x): return float(x.hp))
	var boss := _find(T, func(t): return t.boss)
	if boss == null:
		boss = _min_by(T, func(x): return -float(x.hp))
	var heavy_on: Unit = null   # 강공격이 노리는 동료
	var aoe_soon := false
	var on_me := 0
	var attacks := 0
	for e in enemies():
		var A := act_of(e)
		var all: bool = A.kind == "aoe" or A.get("aoe", false)
		if A.kind == "heavy" and not all and heavy_on == null and e.intent.target and not e.intent.target.dead:
			heavy_on = e.intent.target
		aoe_soon = aoe_soon or A.kind == "aoe" or A.kind == "heavy" and all
		if all or e.intent.target == u:
			on_me += 1
		if A.kind not in ["buff", "def"]:
			attacks += 1
	var ashy := _find(P, func(p): return p.ash >= p.ash_max - 2)
	var very_ashy: bool = ashy != null and ashy.ash >= ashy.ash_max - 1
	var healer := P.any(func(p): return p.id == "mira" and not p.channel)
	var hurt := P.filter(func(p): return p.ratio() < 0.6).size()
	# 위급하면 물건
	if lowest.ratio() < 0.28 and (not healer or L < 2):
		if items.get("herb", 0) > 0:
			return {"item": "herb", "target": lowest}
		if items.get("tonic", 0) > 0 and P.filter(func(p): return p.ratio() < 0.5).size() >= 2:
			return {"item": "tonic", "target": null}
	if very_ashy and items.get("water", 0) > 0 and not healer:
		return {"item": "water", "target": ashy}
	if L <= 1 and items.get("oil", 0) > 0 and u.id != "mira" and T.size() > 1:
		return {"item": "oil", "target": null}
	var pick := func(s: String, t: Unit = null) -> Dictionary: return {"skill": s, "target": t}
	# 숨었다가 나온 차례: 가장 센 공격으로
	if u.st.has("ambush") and boss:
		for s in ["serin_execute", "serin_vital", "serin_twin"]:
			if has.call(s):
				return pick.call(s, boss)
	var boss_heavy: bool = boss != null and act_of(boss).kind == "heavy"
	var strong := boss if boss and boss.boss else weakest
	match u.id:
		"ian":
			if has.call("ian_raise") and fallen():
				return pick.call("ian_raise", fallen()[0])
			if has.call("ian_bulwark") and aoe_soon and P.size() >= 3 and u.ratio() > 0.6 and L >= 4:
				return pick.call("ian_bulwark")
			if heavy_on and heavy_on != u and heavy_on.ratio() < 0.75 and u.ratio() > 0.4:
				return pick.call("ian_guard", heavy_on)
			if has.call("ian_resolve") and u.ratio() < 0.6 and L >= 4:
				return pick.call("ian_resolve", boss)
			if has.call("ian_sweep") and T.size() >= 3 and L >= 3:
				return pick.call("ian_sweep")
			if has.call("ian_hook") and boss and boss.boss and boss_heavy and L >= 2:
				return pick.call("ian_hook", boss)
			if has.call("ian_brace") and u.ash >= u.ash_max - 2:
				return pick.call("ian_brace")
			if has.call("ian_hunt") and boss and boss.shade and L >= 5:
				return pick.call("ian_hunt", boss)
			if has.call("ian_pierce") and boss and boss.def >= 4 and L >= 4:
				return pick.call("ian_pierce", boss)
			if has.call("ian_flurry") and L >= 6:
				return pick.call("ian_flurry", strong)
			return pick.call("ian_strike", weakest)
		"mira":
			if has.call("mira_dew") and hurt >= 2 and L >= 3:
				return pick.call("mira_dew")
			if has.call("mira_heal") and lowest.ratio() < 0.45:
				return pick.call("mira_heal", lowest)
			if has.call("mira_ward") and P.filter(func(p): return p.ash >= p.ash_max - 2).size() >= 2 and L >= 5:
				return pick.call("mira_ward")
			if has.call("mira_heal") and very_ashy:
				return pick.call("mira_heal", ashy)
			if has.call("mira_requiem"):
				var r := _find(T, func(t): return t.shade and not t.boss and t.ratio() <= 0.42)
				if r:
					return pick.call("mira_requiem", r)
			if has.call("mira_veil") and aoe_soon and L >= 5:
				return pick.call("mira_veil")
			if has.call("mira_purify") and T.size() >= 3 and L >= 6:
				return pick.call("mira_purify")
			if has.call("mira_dawn") and T.size() >= 3 and L >= 6:
				return pick.call("mira_dawn")
			if has.call("mira_heal") and lowest.ratio() < 0.65 and L >= 4:
				return pick.call("mira_heal", lowest)
			if has.call("mira_bless") and L >= 5 and lowest.ratio() > 0.7:
				var s := _min_by(P.filter(func(p): return p != u and not p.st.has("atkUp")), func(p): return -p.atk)
				if s:
					return pick.call("mira_bless", s)
			if has.call("mira_spear") and L >= 5 and boss:
				return pick.call("mira_spear", boss)
			if has.call("mira_ember") and boss and boss.boss and not boss.st.has("burn") and L >= 2:
				return pick.call("mira_ember", boss)
			var shade := _find(T, func(t): return t.shade)
			return pick.call("mira_lamp", shade if shade and not weakest.shade else weakest)
		"bran":
			if has.call("bran_endure") and P.size() >= 2 and (aoe_soon or heavy_on) and hurt >= 1 and L >= 6 and not u.st.has("endure"):
				return pick.call("bran_endure")
			if not u.st.has("taunt") and P.size() > 1 and (lowest.ratio() < 0.5 or heavy_on) and lowest != u and u.ratio() > 0.45:
				return pick.call("bran_stand" if has.call("bran_stand") and L >= 3 else "bran_taunt")
			if has.call("bran_wall") and aoe_soon and L >= 4:
				return pick.call("bran_wall")
			if has.call("bran_counter") and on_me >= 2 and L >= 3 and u.ratio() > 0.5:
				return pick.call("bran_counter")
			if has.call("bran_judgment") and boss and L >= 6:
				return pick.call("bran_judgment", boss)
			if has.call("bran_flash") and boss and u.ratio() > 0.7 and L >= 6:
				return pick.call("bran_flash", boss)
			if has.call("bran_spin") and T.size() >= 3 and L >= 4:
				return pick.call("bran_spin")
			if has.call("bran_heavy") and L >= 4:
				return pick.call("bran_heavy", strong)
			return pick.call("bran_smash", weakest)
		"serin":
			if has.call("serin_execute") and L >= 3:
				var x := _find(T, func(t): return t.ratio() <= 0.35 and t.hp > 12)
				if x:
					return pick.call("serin_execute", x)
			if has.call("serin_disarm") and boss and boss.boss and boss_heavy and L >= 5:
				return pick.call("serin_disarm", boss)
			if has.call("serin_bind") and boss and boss.boss and boss_heavy and L >= 3:
				return pick.call("serin_bind", boss)
			if has.call("serin_shadow") and boss and boss.boss and L >= 6:
				return pick.call("serin_shadow")
			if has.call("serin_fog") and T.filter(func(t): return not t.st.has("poison")).size() >= 3 and L >= 4:
				return pick.call("serin_fog")
			if has.call("serin_poison") and boss and boss.boss and not boss.st.has("poison") and L >= 2:
				return pick.call("serin_poison", boss)
			if has.call("serin_smoke") and L >= 7 and attacks >= 3:
				return pick.call("serin_smoke")
			if has.call("serin_dance") and T.size() >= 2 and L >= 5:
				return pick.call("serin_dance")
			if has.call("serin_vital") and L >= 5:
				return pick.call("serin_vital", strong)
			return pick.call("serin_twin", weakest)
		"corwin":
			if has.call("corwin_form") and aoe_soon and L >= 4 and not u.st.has("defUp"):
				return pick.call("corwin_form")
			if has.call("corwin_bash") and boss and boss_heavy and L >= 2:
				return pick.call("corwin_bash", boss)
			if has.call("corwin_rally") and L >= 5 and not u.st.has("atkUp"):
				return pick.call("corwin_rally")
			if has.call("corwin_strike") and L >= 4:
				return pick.call("corwin_strike", boss)
			if has.call("corwin_charge") and L >= 4:
				return pick.call("corwin_charge", boss)
			return pick.call("corwin_slash", weakest)
	return pick.call(u.skills[0], weakest)
