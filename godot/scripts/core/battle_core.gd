class_name BattleCore
extends RefCounted
## 전투 규칙 (화면과 분리). 웹판 js/battle_core.js 에서 서장에 필요한 만큼 옮겼습니다.
## 행동 순서는 속도에 따른 타임라인. 적은 다음 행동(의도)을 미리 드러냅니다.
## '빛'은 일행이 함께 쓰고, '재'는 재그림자에게 맞으면 쌓여 가득 차면 잠식됩니다.
## 일어난 일은 사건 목록(ev)으로 돌려주고, 화면(battle_view)이 차례로 보여 줍니다.

const DIFF := {
	"story": {"hp": 0.58, "atk": 0.6, "light": 2, "crit": 0.12},
	"normal": {"hp": 1.0, "atk": 1.0, "light": 0, "crit": 0.08},
	"hard": {"hp": 1.28, "atk": 1.2, "light": -1, "crit": 0.06},
}


class Unit extends RefCounted:
	var uid := 0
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
	var ash := 0
	var ash_max := 5
	var skills: Array = []
	var ai: Array = []
	var pattern: Array = []
	var pi := 0
	var intent := {}    # { act: 행동 id, target: Unit }
	var dead := false
	var guard := false
	var stun := 0
	var protected_by: Unit
	var protecting: Unit

	func label() -> String:
		return name + " " + tag if tag != "" else name

	func period() -> float:
		return 1000.0 / spd

	func ratio() -> float:
		return float(hp) / max_hp


var def: Dictionary
var rng: Callable       # 0 ~ 1
var diff: Dictionary
var units: Array[Unit] = []
var light := 3
var items := {}
var used := {}
var outcome := ""
var e_atk := 1.0
var e_hp := 1.0
var _fired := {}


## o: diff · items · lv · picks · looks · charm · assist(진 횟수)
func _init(definition: Dictionary, party: Array, o: Dictionary, random: Callable = randf) -> void:
	def = definition
	rng = random
	diff = DIFF["normal" if def.has("tutorial") else o.get("diff", "normal")]
	light = clampi(int(def.get("light", 3)) + diff.light, 0, 10)
	items = o.get("items", {}).duplicate()
	for id in party:
		_add_hero(id, o)
	e_atk = diff.atk
	if o.get("assist", 0) > 0:
		e_atk *= maxf(0.7, 1.0 - 0.1 * o.assist)   # 질 때마다 적이 조금씩 약해짐
	e_hp = diff.hp
	for k in def.enemies:
		_add_enemy(k)
	for u in units:
		u.ct = u.period() * (0.3 + rng.call() * 0.25 if u.hero else 0.4 + rng.call() * 0.4)
	for u in enemies():
		_choose_intent(u)


func _add_hero(id: String, o: Dictionary) -> void:
	var H: Dictionary = DB.d.heroes[id]
	var lvl: float = (o.get("lv", 1) - 1) * 0.625
	var u := Unit.new()
	u.uid = units.size()
	u.id = id
	u.name = H.name
	u.look = o.get("looks", {}).get(id, id)
	u.row = int(H.row)
	u.max_hp = roundi(H.hp[0] + H.hp[1] * lvl)
	u.hp = u.max_hp
	u.atk = H.atk[0] + H.atk[1] * lvl
	u.def = H.def[0] + H.def[1] * lvl
	u.spd = H.spd
	u.ash_max = 6 if o.get("charm", false) else 5
	for s in DB.d.base_skills[id]:
		if s[0] <= State.chapter:
			u.skills.append(s[1])
	u.skills.append_array(o.get("picks", {}).get(id, {}).values())
	units.append(u)


func _add_enemy(key: String) -> void:
	var E: Dictionary = DB.d.enemies[key]
	var u := Unit.new()
	u.uid = units.size()
	u.hero = false
	u.id = key
	u.name = E.name
	u.mon = E.has("art")
	u.look = E.get("art", E.get("look", ""))
	u.max_hp = roundi(E.hp * e_hp)
	u.hp = u.max_hp
	u.atk = E.atk * e_atk
	u.def = E.def
	u.spd = E.spd
	u.shade = E.get("shade", false)
	u.boss = E.get("boss", false)
	u.ai = E.get("ai", [])
	u.pattern = E.get("pattern", [])
	if not u.boss:
		var same := units.filter(func(x): return x.id == key)
		if same.size() == 1:
			same[0].tag = "A"
		if same.size() > 0:
			u.tag = "ABCDEFG"[same.size()]
	units.append(u)


func party() -> Array[Unit]:
	return units.filter(func(u): return u.hero and not u.dead)


func enemies() -> Array[Unit]:
	return units.filter(func(u): return not u.hero and not u.dead)


# ───── 차례 ─────
func _first(ct: Dictionary) -> Unit:
	var best: Unit = null
	for u in ct:
		if best == null or ct[u] < ct[best] or (ct[u] == ct[best] and u.hero and not best.hero):
			best = u
	return best


func timeline(n := 8) -> Array[Unit]:
	var ct := {}
	for u in units:
		if not u.dead:
			ct[u] = u.ct
	var out: Array[Unit] = []
	while out.size() < n and not ct.is_empty():
		var u := _first(ct)
		out.append(u)
		var t: float = ct[u]
		for x in ct:
			ct[x] -= t
		ct[u] = u.period()
	return out


## 다음 차례인 쪽을 돌려줌: { u, ev, skip }
func next_turn() -> Dictionary:
	var ct := {}
	for x in units:
		if not x.dead:
			ct[x] = x.ct
	var u := _first(ct)
	var t := maxf(0.0, u.ct)
	for x in ct:
		x.ct -= t
	u.ct = u.period()
	u.guard = false
	if u.protecting:
		if u.protecting.protected_by == u:
			u.protecting.protected_by = null
		u.protecting = null
	if u.stun > 0:
		u.stun -= 1
		if not u.hero:
			_choose_intent(u)   # 기절하면 준비하던 행동을 잃음
		return {"u": u, "ev": [{"t": "stunned", "u": u}], "skip": true}
	return {"u": u, "ev": [], "skip": false}


## 전투 중 대사: at = "start" 또는 "hp"
func start_says() -> Array:
	return _says(func(e): return e.at == "start")


func _says(test: Callable) -> Array:
	var out := []
	var ev: Array = def.get("events", [])
	for i in ev.size():
		if not _fired.has(i) and test.call(ev[i]):
			_fired[i] = true
			out.append({"t": "say", "lines": ev[i].say})
	return out


# ───── 피해 · 회복 ─────
func _hit(src: Unit, tgt: Unit, power: float) -> Dictionary:
	var dmg: float = src.atk * power * (0.92 + rng.call() * 0.16) - tgt.def * 0.5
	var crit := false
	if src.hero and rng.call() < diff.crit:
		crit = true
		dmg *= 1.5
	if tgt.guard:
		dmg *= 0.5
	var e := _damage(src, tgt, maxi(1, roundi(dmg)))
	e.crit = crit
	return e


func _damage(src: Unit, tgt: Unit, dmg: int) -> Dictionary:
	# 일정 체력에서 물러나는 상대는 한 번에 큰 피해를 받아도 쓰러지지 않고 무릎을 꿇음
	if def.has("endAt") and tgt.id == def.endAt.id and dmg >= tgt.hp:
		dmg = maxi(0, tgt.hp - 1)
	tgt.hp = maxi(0, tgt.hp - dmg)
	if tgt.hp == 0:
		tgt.dead = true
		tgt.guard = false
		tgt.stun = 0
		tgt.ash = 0
		tgt.protected_by = null
		tgt.protecting = null
		for x in units:
			if x.protected_by == tgt:
				x.protected_by = null
	return {"t": "hit", "u": tgt, "src": src, "dmg": dmg, "hp": tgt.hp, "died": tgt.dead, "crit": false, "burst": false, "ash": false}


func _heal(u: Unit, n: float, ev: Array) -> void:
	if u.dead or n <= 0:
		return
	var before := u.hp
	u.hp = mini(u.max_hp, u.hp + roundi(n))
	ev.append({"t": "heal", "u": u, "n": u.hp - before, "hp": u.hp})


func _add_ash(u: Unit, n: int, ev: Array) -> void:
	u.ash += n
	if u.ash >= u.ash_max:
		u.ash = 0
		ev.append({"t": "consume", "u": u})
		var e := _damage(null, u, roundi(u.max_hp * 0.2))
		e.ash = true
		ev.append(e)
		if not u.dead:
			u.stun = maxi(u.stun, 1)
	else:
		ev.append({"t": "ash", "u": u, "n": u.ash})


func _cleanse(u: Unit, n: int, ev: Array) -> void:
	if u.ash > 0:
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


func _check(ev: Array) -> void:
	if outcome != "":
		return
	for u in enemies():
		ev.append_array(_says(func(e): return e.at == "hp" and e.id == u.id and u.ratio() <= e.below))
	if party().is_empty():
		outcome = "lose"
	elif def.has("endAt"):
		for u in units:
			if u.id == def.endAt.id and u.ratio() <= def.endAt.hp:
				outcome = "win"
				ev.append({"t": "yield", "u": u})
	if outcome == "" and enemies().is_empty():
		outcome = "win"


# ───── 적 ─────
func _pick_target() -> Unit:
	var P := party()
	if P.is_empty():
		return null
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


func act_of(e: Unit) -> Dictionary:
	return DB.d.acts[e.intent.act]


func _choose_intent(e: Unit) -> void:
	var key: String
	if e.pattern:
		key = e.pattern[e.pi % e.pattern.size()]
		e.pi += 1
	else:
		key = e.ai[int(rng.call() * e.ai.size())]
	e.intent = {"act": key, "target": _pick_target() if DB.d.acts[key].kind in ["atk", "heavy"] else null}


func _retarget() -> void:
	for e in enemies():
		if act_of(e).kind in ["atk", "heavy"] and (e.intent.target == null or e.intent.target.dead):
			e.intent.target = _pick_target()


func enemy_act(e: Unit) -> Array:
	var ev := []
	_retarget()
	var A := act_of(e)
	ev.append({"t": "act", "u": e, "name": A.name, "kind": A.kind})
	if A.kind == "def":
		e.guard = true
		ev.append({"t": "status", "u": e, "text": "방어 태세"})
	else:
		var t: Unit = e.intent.target
		if t.protected_by and not t.protected_by.dead:   # 수호: 지켜 주는 동료가 대신 맞음
			ev.append({"t": "redirect", "from": t, "to": t.protected_by})
			t = t.protected_by
		ev.append(_hit(e, t, A.pow))
		if not t.dead:
			if A.has("ash"):
				_add_ash(t, int(A.ash), ev)
			if A.has("stun") and not t.dead:
				t.stun = maxi(t.stun, int(A.stun))
			if A.has("delay"):
				_delay(t, A.delay, ev)
	if not e.dead:
		_choose_intent(e)
	_check(ev)
	return ev


# ───── 일행 ─────
func can_use(sk: String) -> bool:
	return DB.d.skills[sk].get("cost", 0) <= light


func consumables() -> Array:
	return ["herb", "tonic", "oil"].filter(func(k): return items.get(k, 0) > 0)


## cmd: { skill 또는 item, target }
func hero_act(u: Unit, cmd: Dictionary) -> Array:
	var ev := []
	var tgt: Unit = cmd.get("target")
	if cmd.has("item"):
		return _use_item(u, cmd.item, tgt, ev)
	var S: Dictionary = DB.d.skills[cmd.skill]
	var cost := int(S.get("cost", 0))
	if cost:
		light -= cost
		ev.append({"t": "light", "n": -cost})
	ev.append({"t": "act", "u": u, "name": S.name, "anim": S.anim, "tgt": S.tgt})
	match S.tgt:
		"enemy":
			_strike(u, tgt if tgt and not tgt.dead else enemies()[0], S, ev)
		"allEnemies":
			for t in enemies():
				_strike(u, t, S, ev)
		"ally":
			if tgt == null or tgt.dead:
				tgt = u
			if S.get("protect", false):
				if tgt != u:
					tgt.protected_by = u
					u.protecting = tgt
					ev.append({"t": "status", "u": tgt, "text": "수호받음"})
				u.guard = true
				_retarget()
			if S.has("heal"):
				_heal(tgt, tgt.max_hp * S.heal + u.atk * S.healAtk, ev)
				_cleanse(tgt, int(S.cleanse), ev)
		"self":
			u.guard = true
			ev.append({"t": "status", "u": u, "text": "방어"})
	if S.has("gain"):
		_gain(int(S.gain), ev)
	_check(ev)
	return ev


func _strike(u: Unit, t: Unit, S: Dictionary, ev: Array) -> void:
	var e := _hit(u, t, S.pow)
	ev.append(e)
	if t.dead:
		return
	if S.has("delay"):
		_delay(t, S.delay, ev)
	# 빛이 재로 된 적에 닿으면: 재가 흩뿌려지며 (배율 - 1) 만큼 한 번 더
	if t.shade and S.has("vsShade"):
		var b := _damage(u, t, maxi(1, roundi(e.dmg * (S.vsShade - 1.0))))
		b.burst = true
		ev.append(b)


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
	_check(ev)
	return ev


## 자동 전투 (그리고 검사용 시뮬레이션)
func auto(u: Unit) -> Dictionary:
	var P := party()
	var T := enemies()
	var lowest := _min_by(P, func(x): return x.ratio())
	var weakest := _min_by(T, func(x): return float(x.hp))
	var healer := P.any(func(p): return p.id == "mira")
	if lowest.ratio() < 0.28 and (not healer or light < 2):
		if items.get("herb", 0) > 0:
			return {"item": "herb", "target": lowest}
		if items.get("tonic", 0) > 0 and P.filter(func(p): return p.ratio() < 0.5).size() >= 2:
			return {"item": "tonic", "target": null}
	if light <= 1 and items.get("oil", 0) > 0 and u.id != "mira" and T.size() > 1:
		return {"item": "oil", "target": null}
	if u.id == "ian":
		for e in T:
			if act_of(e).kind != "heavy" or e.intent.target == null or e.intent.target.dead:
				continue
			var t: Unit = e.intent.target
			if t != u and t.ratio() < 0.75 and u.ratio() > 0.4:
				return {"skill": "ian_guard", "target": t}
			break
		if "ian_sweep" in u.skills and T.size() >= 3 and light >= 3:
			return {"skill": "ian_sweep", "target": null}
		if "ian_hook" in u.skills and T[0].boss and act_of(T[0]).kind == "heavy" and light >= 2:
			return {"skill": "ian_hook", "target": T[0]}
		return {"skill": "ian_strike", "target": weakest}
	if can_use("mira_heal"):
		if lowest.ratio() < 0.45:
			return {"skill": "mira_heal", "target": lowest}
		for p in P:
			if p.ash >= p.ash_max - 2:
				if p.ash >= p.ash_max - 1:
					return {"skill": "mira_heal", "target": p}
				break
		if lowest.ratio() < 0.65 and light >= 4:
			return {"skill": "mira_heal", "target": lowest}
	return {"skill": "mira_lamp", "target": weakest}


func _min_by(list: Array[Unit], key: Callable) -> Unit:
	var best: Unit = null
	for u in list:
		if best == null or key.call(u) < key.call(best):
			best = u
	return best
