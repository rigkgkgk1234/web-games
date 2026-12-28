class_name Cond
## 대본의 조건식:  a >= 3 && !b || c == 'x'

static var _re: RegEx
static var _known := {}   # 식 → 나눈 낱말 (무대에서 매 장면 살피므로 한 번만 나눔)


static func tokens(src: String) -> PackedStringArray:
	if _known.has(src):
		return _known[src]
	if _re == null:
		_re = RegEx.create_from_string("\\s*(>=|<=|==|!=|&&|\\|\\||[()!<>]|-?\\d+(?:\\.\\d+)?|'[^']*'|[A-Za-z_]\\w*)")
	var out: PackedStringArray = []
	var pos := 0
	while pos < src.length():
		var m := _re.search(src, pos)
		if m == null or m.get_start() != pos:
			if src.substr(pos).strip_edges() != "":
				push_error("조건식 오류: " + src)
			break
		out.append(m.get_string(1))
		pos = m.get_end()
	_known[src] = out
	return out


## resolve: 이름 → 값
static func check(src: String, resolve: Callable) -> bool:
	if src == "":
		return true
	var t := tokens(src)
	var k := [0]
	var r = _or(t, k, resolve)
	if k[0] != t.size():
		push_error("조건식 오류: " + src)
	return _true(r)


static func _peek(t: PackedStringArray, k: Array) -> String:
	return t[k[0]] if k[0] < t.size() else ""


static func _or(t: PackedStringArray, k: Array, r: Callable) -> Variant:
	var a = _and(t, k, r)
	while _peek(t, k) == "||":
		k[0] += 1
		var b = _and(t, k, r)
		a = _true(a) or _true(b)
	return a


static func _and(t: PackedStringArray, k: Array, r: Callable) -> Variant:
	var a = _cmp(t, k, r)
	while _peek(t, k) == "&&":
		k[0] += 1
		var b = _cmp(t, k, r)
		a = _true(a) and _true(b)
	return a


static func _cmp(t: PackedStringArray, k: Array, r: Callable) -> Variant:
	var a = _primary(t, k, r)
	while _peek(t, k) in [">=", "<=", "==", "!=", ">", "<"]:
		var op := t[k[0]]
		k[0] += 1
		var b = _primary(t, k, r)
		match op:
			">=": a = num(a) >= num(b)
			"<=": a = num(a) <= num(b)
			">": a = num(a) > num(b)
			"<": a = num(a) < num(b)
			"==": a = _same(a, b)
			"!=": a = not _same(a, b)
	return a


static func _primary(t: PackedStringArray, k: Array, r: Callable) -> Variant:
	var s := _peek(t, k)
	k[0] += 1
	if s == "(":
		var e = _or(t, k, r)
		k[0] += 1
		return e
	if s == "!":
		return not _true(_primary(t, k, r))
	if s == "true" or s == "false":
		return s == "true"
	if s.begins_with("'"):
		return s.substr(1, s.length() - 2)
	if s.is_valid_float():
		return s.to_float()
	if s == "":
		push_error("조건식이 끝남")
		return false
	return r.call(s)


static func _same(a: Variant, b: Variant) -> bool:
	return str(a) == str(b) if a is String or b is String else num(a) == num(b)


static func num(x: Variant) -> float:
	if x is bool:
		return 1.0 if x else 0.0
	return x.to_float() if x is String else float(x)


static func _true(x: Variant) -> bool:
	if x is String:
		return x != "" and x != "0"
	return bool(x)
