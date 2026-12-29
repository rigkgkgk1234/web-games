class_name StoryParser
## 대본(story/*.txt) 해석기. 웹판과 같은 문법입니다.
##   == 라벨                                장면 시작
##   화자/표정: 대사                         대화
##   그 밖의 줄                              서술
##   ? 안내글                                바로 아래 선택지 위에 보이는 글
##   * 선택지 {조건|잠금 사유} [효과, 효과]    (*! 는 시간 초과 때의 기본값)
##   @if 조건 / @elif / @else                (들여쓰기 2칸)
##   @명령 인자…
##   // 주석

var labels := {}   # 라벨 → 블록 id
var blocks := {}   # 블록 id → 줄 묶음
var errors: Array[String] = []
var _lines: Array = []
var _i := 0
var _file := ""
var _say := RegEx.create_from_string("^([가-힣A-Za-z0-9 ?]{1,12}?)(?:@([a-z_0-9]+))?(?:/([가-힣]+))?:\\s+(.+)$")
var _fx := RegEx.create_from_string("\\[([^\\]]*)\\]\\s*$")
var _cond := RegEx.create_from_string("\\{([^}]*)\\}\\s*$")


func load_file(path: String) -> void:
	_file = path.get_file().get_basename()
	parse(FileAccess.get_file_as_string(path))


func parse(src: String) -> void:
	_lines = []
	_i = 0
	var no := 0
	for s in src.split("\n"):
		no += 1
		s = s.replace("\r", "")
		var t := s.strip_edges()
		if t != "" and not t.begins_with("//"):
			_lines.append({"ind": s.length() - s.lstrip(" ").length(), "text": t, "no": no})
	while _i < _lines.size():
		var L: Dictionary = _lines[_i]
		if not L.text.begins_with("== "):
			errors.append("%s 라벨 밖의 줄: %s" % [_at(L), L.text])
			_i += 1
			continue
		var label: String = L.text.substr(3).strip_edges()
		if labels.has(label):
			errors.append("%s 라벨 중복: %s" % [_at(L), label])
		_i += 1
		var n := [0]
		labels[label] = _register(label, _block(0), n)


func _register(label: String, nodes: Array, n: Array) -> String:
	var id := "%s#%d" % [label, n[0]]
	n[0] += 1
	blocks[id] = nodes
	for x in nodes:
		for o in x.get("opts", x.get("branches", [])):
			o.b = _register(label, o.block, n)
			o.erase("block")
	return id


func _at(L: Dictionary) -> String:
	return "%s:%d" % [_file, L.no]


func _here(ind: int, prefixes: Array) -> bool:
	return _i < _lines.size() and _lines[_i].ind == ind and prefixes.any(func(p): return _lines[_i].text.begins_with(p))


func _block(ind: int) -> Array:
	var nodes := []
	var timed := 0.0
	var prompt := ""
	while _i < _lines.size():
		var L: Dictionary = _lines[_i]
		var t: String = L.text
		if t.begins_with("== ") or L.ind < ind:
			break
		if L.ind > ind:
			errors.append("%s 들여쓰기 오류: %s" % [_at(L), t])
			_i += 1
			continue
		var at := _at(L)
		if _here(ind, ["* ", "*! "]):
			var opts := []
			while _here(ind, ["* ", "*! "]):
				var o := _option(_lines[_i].text)
				_i += 1
				o.block = _block(ind + 2)
				opts.append(o)
			nodes.append({"t": "choice", "opts": opts, "timed": timed, "prompt": prompt, "at": at})
			timed = 0.0
			prompt = ""
			continue
		if t.begins_with("@if "):
			var br := []
			var first := true
			while first or _here(ind, ["@elif ", "@else"]):
				first = false
				var s: String = _lines[_i].text
				_i += 1
				br.append({"cond": "" if s == "@else" else s.substr(s.find(" ") + 1).strip_edges(), "block": _block(ind + 2)})
			nodes.append({"t": "if", "branches": br, "at": at})
			continue
		_i += 1
		if t.begins_with("? "):
			prompt = t.substr(2).strip_edges()
		elif t.begins_with("@note"):
			var body: PackedStringArray = []
			while _i < _lines.size() and _lines[_i].ind > ind:
				body.append(_lines[_i].text)
				_i += 1
			nodes.append({"t": "note", "title": t.substr(5).strip_edges(), "text": "\n".join(body), "at": at})
		elif t.begins_with("@timed"):
			timed = t.substr(6).to_float()
		elif t.begins_with("@"):
			var sp := t.find(" ")
			var args := "" if sp < 0 else t.substr(sp + 1).strip_edges()
			nodes.append({"t": "cmd", "name": t.substr(1) if sp < 0 else t.substr(1, sp - 1), "args": args, "argv": args.split(" ", false), "at": at})
		else:
			var m := _say.search(t)
			if m:
				nodes.append({"t": "say", "who": m.get_string(1).strip_edges(), "look": m.get_string(2), "expr": m.get_string(3), "text": m.get_string(4), "at": at})
			else:
				nodes.append({"t": "nar", "text": t, "at": at})
	return nodes


func _option(t: String) -> Dictionary:
	var o := {"def": t.begins_with("*!"), "fx": [], "cond": "", "lock": "", "vis": ""}
	var s := t.substr(t.find(" ") + 1).strip_edges()
	var m := _fx.search(s)
	if m:
		for x in m.get_string(1).split(",", false):
			o.fx.append(x.strip_edges())
		s = s.substr(0, m.get_start()).strip_edges()
	m = _cond.search(s)
	if m:
		var p := m.get_string(1).replace("||", "\u0001").split("|")   # "||"(또는)은 나누지 않음
		for k in p.size():
			p[k] = p[k].replace("\u0001", "||")
		o.cond = p[0].strip_edges()
		o.lock = p[1].strip_edges() if p.size() > 1 else ""
		o.vis = p[2].strip_edges() if p.size() > 2 else ""   # 잠긴 채로 보여 줄 조건 (없으면 늘 보임)
		s = s.substr(0, m.get_start()).strip_edges()
	o.text = s
	return o
