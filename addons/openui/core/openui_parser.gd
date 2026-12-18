class_name OpenUIParser
extends RefCounted

## OpenUI Lang 1.0 parser: prepared text -> statements -> AST program.
## Batch parse(), streaming push_chunk()/end_stream() (streaming equals batch
## per spec 4), edit merging (spec 7), and serialization (spec 9.2).
##
## AST nodes are Dictionaries with key "k":
##   lit {v} | ref {name} | state {name} | call {name, at, args[]}
##   arr {items[]} | obj {entries[[key,node]]} | member {base, field}
##   index {base, idx} | unary {op, x} | binary {op, l, r}
##   ternary {c, a, b} | bind {name, x}

const Lexer := preload("res://addons/openui/core/openui_lexer.gd")

var lib
var _buffer := ""
var _started := false


func _init(library = null) -> void:
	lib = library


# ---------------------------------------------------------------------------
# Expression parser (spec 1.5 / 1.6)
# ---------------------------------------------------------------------------

class _ExprParser:
	var toks: Array
	var pos := 0

	func _init(t: Array) -> void:
		toks = t

	func peek() -> Dictionary:
		while pos < toks.size() and toks[pos]["t"] == "nl":
			pos += 1
		return toks[pos] if pos < toks.size() else {"t": "eof"}

	func next() -> Dictionary:
		var t := peek()
		if pos < toks.size():
			pos += 1
		return t

	func at_end() -> bool:
		return peek()["t"] == "eof"

	func skip_nls() -> void:
		peek()

	func parse_expression() -> Variant:
		return _ternary()

	func _ternary() -> Variant:
		var c := _or()
		if c == null and _err():
			return null
		if peek()["t"] == "quest":
			next()
			var a := _ternary()
			if peek()["t"] == "colon":
				next()
			var b := _ternary()
			return {"k": "ternary", "c": c, "a": a, "b": b}
		return c

	func _or() -> Variant:
		var l := _and()
		while peek()["t"] == "op" and peek()["v"] == "||":
			next()
			l = {"k": "binary", "op": "||", "l": l, "r": _and()}
		return l

	func _and() -> Variant:
		var l := _equality()
		while peek()["t"] == "op" and peek()["v"] == "&&":
			next()
			l = {"k": "binary", "op": "&&", "l": l, "r": _equality()}
		return l

	func _equality() -> Variant:
		var l := _comparison()
		while peek()["t"] == "op" and ["==", "!="].has(peek()["v"]):
			var op: String = next()["v"]
			l = {"k": "binary", "op": op, "l": l, "r": _comparison()}
		return l

	func _comparison() -> Variant:
		var l := _additive()
		while peek()["t"] == "op" and [">", "<", ">=", "<="].has(peek()["v"]):
			var op: String = next()["v"]
			l = {"k": "binary", "op": op, "l": l, "r": _additive()}
		return l

	func _additive() -> Variant:
		var l := _multiplicative()
		while peek()["t"] == "op" and ["+", "-"].has(peek()["v"]):
			var op: String = next()["v"]
			l = {"k": "binary", "op": op, "l": l, "r": _multiplicative()}
		return l

	func _multiplicative() -> Variant:
		var l := _unary()
		while peek()["t"] == "op" and ["*", "/", "%"].has(peek()["v"]):
			var op: String = next()["v"]
			l = {"k": "binary", "op": op, "l": l, "r": _unary()}
		return l

	func _unary() -> Variant:
		var t := peek()
		if t["t"] == "op" and (t["v"] == "!" or t["v"] == "-"):
			next()
			return {"k": "unary", "op": t["v"], "x": _unary()}
		return _postfix()

	func _postfix() -> Variant:
		var e := _primary()
		while true:
			var t := peek()
			if t["t"] == "dot":
				next()
				var f := _field_name()
				e = {"k": "member", "base": e, "field": f}
			elif t["t"] == "lbracket":
				next()
				var idx := _ternary()
				if peek()["t"] == "rbracket":
					next()
				e = {"k": "index", "base": e, "idx": idx}
			elif t["t"] == "lparen":
				# A member access or a non-call name is never callable:
				# discard the parenthesized group (arguments are lost).
				_discard_parens()
			else:
				break
		return e

	func _discard_parens() -> void:
		var depth := 0
		while not at_end():
			var t := next()
			if t["t"] == "lparen":
				depth += 1
			elif t["t"] == "rparen":
				depth -= 1
				if depth <= 0:
					return

	func _field_name() -> String:
		var t := next()
		match t["t"]:
			"ident", "kw", "at":
				return str(t["v"])
			"state":
				return str(t["v"])
			"str":
				return str(t["v"])
			"num":
				var s = str(t["v"])
				# Consecutive .digits continue the field name: m.0.1 -> "0.1".
				while peek()["t"] == "dot" and _dot_digit():
					next()
					var nt := next()
					s += "." + str(nt["v"])
				return s
			_:
				return "?"

	func _dot_digit() -> bool:
		if pos + 1 < toks.size() and toks[pos]["t"] == "dot" and toks[pos + 1]["t"] == "num":
			return true
		return false

	func _primary() -> Variant:
		var t := next()
		match t["t"]:
			"num", "str":
				return {"k": "lit", "v": t["v"]}
			"badnum":
				return {"k": "lit", "v": null}
			"kw":
				match t["v"]:
					"true": return {"k": "lit", "v": true}
					"false": return {"k": "lit", "v": false}
					_: return {"k": "lit", "v": null}
			"state":
				# "$name = expression" inside an expression: binding assignment.
				var p := peek()
				if p["t"] == "op" and p["v"] == "=":
					next()
					return {"k": "bind", "name": "$" + str(t["v"]), "x": _ternary()}
				return {"k": "state", "name": "$" + str(t["v"])}
			"at":
				if peek()["t"] == "lparen":
					next()
					var args := _args("rparen")
					return {"k": "call", "name": str(t["v"]), "at": true, "args": args}
				return {"k": "ref", "name": "@" + str(t["v"])}
			"ident":
				var nm = str(t["v"])
				if peek()["t"] == "lparen" and _is_upper(nm[0]):
					next()
					var args := _args("rparen")
					return {"k": "call", "name": nm, "at": false, "args": args}
				if peek()["t"] == "lparen":
					# "Count(x)": the reference Count, arguments lost.
					_discard_parens()
				return {"k": "ref", "name": nm}
			"lbracket":
				var items := _args("rbracket")
				return {"k": "arr", "items": items}
			"lbrace":
				return _object()
			"lparen":
				var e := _ternary()
				if peek()["t"] == "rparen":
					next()
				return e
			_:
				return null

	func _is_upper(c: String) -> bool:
		return c >= "A" and c <= "Z"

	func _args(closer: String) -> Array:
		var out: Array = []
		while not at_end() and peek()["t"] != closer:
			if peek()["t"] == "comma":
				next()
				continue
			var e := _ternary()
			if e != null:
				out.append(e)
			else:
				next()  # skip an unusable token
		if peek()["t"] == closer:
			next()
		return out

	func _object() -> Variant:
		var entries: Array = []
		while not at_end() and peek()["t"] != "rbrace":
			if peek()["t"] == "comma":
				next()
				continue
			var kt := next()
			var key := "?"
			match kt["t"]:
				"ident", "kw", "str", "at":
					key = str(kt["v"])
				"state":
					key = str(kt["v"])  # $ is dropped (stored without it)
				"num":
					key = _num_key(kt["v"])
				_:
					key = "?"
			if peek()["t"] == "colon":
				next()
			var v := _ternary()
			entries.append([key, v])
		if peek()["t"] == "rbrace":
			next()
		return {"k": "obj", "entries": entries}

	func _num_key(v: Variant) -> String:
		if v is float and v == floorf(v):
			return str(int(v))
		return str(v)

	func _err() -> bool:
		return false


# ---------------------------------------------------------------------------
# Program assembly
# ---------------------------------------------------------------------------

## Parse one prepared statement text into {name, kind, ast, raw} or {} if the
## text has no "name = expression" shape.
func _parse_statement(text: String) -> Dictionary:
	var toks := Lexer.lex(text)
	if toks.size() < 2:
		return {}
	var p = _ExprParser.new(toks)
	var first := p.next()
	var name := ""
	if first["t"] == "ident":
		name = str(first["v"])
	elif first["t"] == "state":
		name = "$" + str(first["v"])
	else:
		return {}
	var eq := p.next()
	if not (eq["t"] == "op" and eq["v"] == "="):
		return {}
	var rhs: Variant = p.parse_expression()
	if rhs == null:
		return {}
	var kind := "value"
	if typeof(rhs) == TYPE_DICTIONARY and rhs.get("k") == "call" and not rhs.get("at"):
		if rhs["name"] == "Query":
			kind = "query"
		elif rhs["name"] == "Mutation":
			kind = "mutation"
	if kind == "value" and name.begins_with("$"):
		kind = "state"
	return {"name": name, "kind": kind, "ast": rhs, "raw": text}


## Parse a full program text. final=false means we are mid-stream.
func parse(text: String, final: bool = true) -> Dictionary:
	var src := Lexer.prepare(text)
	var parts := Lexer.split_statements(src)
	var order: Array = []
	var stmts := {}
	var statement_count := 0
	var incomplete := false
	if src.strip_edges() == "":
		incomplete = true
	for i in range(parts.size()):
		var part: Dictionary = parts[i]
		var stext: String = part["text"]
		var is_last := i == parts.size() - 1
		var needed := false
		if not part["complete"]:
			var r := Lexer.implicit_close(stext)
			stext = r["text"]
			needed = r["needed"]
			if is_last and needed:
				incomplete = true
		var stmt := _parse_statement(stext)
		if stmt.is_empty():
			continue
		# Count declarations before resolving repeated names to their last value.
		statement_count += 1
		if not part["complete"] and needed and stmts.has(stmt["name"]) and not final:
			continue  # pending statement never replaces a completed one
		if stmts.has(stmt["name"]):
			order.erase(stmt["name"])  # last definition wins, keep last position
		stmts[stmt["name"]] = stmt
		order.append(stmt["name"])
	var program := {
		"statement_count": statement_count,
		"order": order,
		"stmts": stmts,
		"incomplete": incomplete,
		"source_empty": src.strip_edges() == "",
		"had_text": text.strip_edges() != "",
	}
	return program


# ---------------------------------------------------------------------------
# Streaming (spec 4)
# ---------------------------------------------------------------------------

func reset_stream() -> void:
	_buffer = ""
	_started = false


func push_chunk(chunk: String) -> Dictionary:
	if _started:
		pass
	_buffer += chunk
	_started = true
	return parse(_buffer, false)


func end_stream() -> Dictionary:
	var p := parse(_buffer, true)
	reset_stream()
	return p


# ---------------------------------------------------------------------------
# Incremental editing (spec 7)
# ---------------------------------------------------------------------------

## Merge a patch text into the current program text; returns merged text.
func merge_patch(current_text: String, patch_text: String) -> String:
	var cur := parse(current_text, true)
	var patch := parse(patch_text, true)
	var order: Array = cur["order"].duplicate()
	var stmts: Dictionary = {}
	for nm in order:
		stmts[nm] = cur["stmts"][nm]

	for pname in patch["order"]:
		var pst: Dictionary = patch["stmts"][pname]
		var is_null: bool = typeof(pst["ast"]) == TYPE_DICTIONARY \
			and pst["ast"].get("k") == "lit" and pst["ast"].get("v") == null \
			and pst["kind"] != "query" and pst["kind"] != "mutation"
		if stmts.has(pname):
			if is_null:
				stmts.erase(pname)
				order.erase(pname)
			else:
				stmts[pname] = pst
		else:
			if not is_null:
				stmts[pname] = pst
				order.append(pname)

	# Garbage-collect statements the root cannot reach (only when a root
	# statement exists). State/query/mutation statements are always kept.
	if stmts.has("root"):
		var reachable := _reachable_set(stmts, "root")
		var keep: Array = []
		for nm in order:
			var st: Dictionary = stmts[nm]
			if reachable.has(nm) or ["state", "query", "mutation"].has(st["kind"]):
				keep.append(nm)
		order = keep

	var out: Array = []
	for nm in order:
		out.append(stmts[nm]["raw"])
	return "\n".join(out) + "\n"


## Names of statements statically reachable from `entry` (plus refs inside any
## query/mutation arguments, which are always roots of reachability).
static func _reachable_set(stmts: Dictionary, entry: String) -> Dictionary:
	var reach := {}
	var stack: Array = []
	if stmts.has(entry):
		reach[entry] = true
		stack.append(entry)
	for nm in stmts.keys():
		var st: Dictionary = stmts[nm]
		if st["kind"] == "query" or st["kind"] == "mutation":
			for r in collect_refs(st["ast"]):
				if stmts.has(r) and not reach.has(r):
					reach[r] = true
					stack.append(r)
	while not stack.is_empty():
		var nm: String = stack.pop_back()
		var st: Dictionary = stmts.get(nm, {})
		if st.is_empty():
			continue
		for r in collect_refs(st["ast"]):
			if stmts.has(r) and not reach.has(r):
				reach[r] = true
				stack.append(r)
	return reach


## All plain-reference names in an AST (not $state reads).
static func collect_refs(node: Variant, out: Array = []) -> Array:
	if typeof(node) != TYPE_DICTIONARY:
		return out
	match node.get("k"):
		"ref":
			if not str(node["name"]).begins_with("@"):
				out.append(node["name"])
		"call", "unary":
			for a in node.get("args", []):
				collect_refs(a, out)
			if node.has("x"):
				collect_refs(node["x"], out)
		"arr":
			for a in node["items"]:
				collect_refs(a, out)
		"obj":
			for e in node["entries"]:
				collect_refs(e[1], out)
		"member", "index", "bind":
			collect_refs(node["base"] if node.has("base") else node["x"], out)
			if node.has("idx"):
				collect_refs(node["idx"], out)
		"binary":
			collect_refs(node["l"], out)
			collect_refs(node["r"], out)
		"ternary":
			collect_refs(node["c"], out)
			collect_refs(node["a"], out)
			collect_refs(node["b"], out)
	return out


# ---------------------------------------------------------------------------
# Serialization (spec 9.2)
# ---------------------------------------------------------------------------

## Serialize a rendered tree (evaluator output with __stmt markers) back to
## source text. The entry comes first; named components become statements,
## children before parents.
func serialize_tree(root: Variant, stmts: Dictionary, entry_name: String) -> String:
	var named: Array = []   # post-order list of [name, comp]
	_emit_named(root, named)
	var lines: Array = []
	var root_stmt := _serialize_stmt(entry_name, root)
	lines.append(root_stmt)
	for pair in named:
		lines.append(pair[0] + " = " + _serialize_value(pair[1], {pair[0]: true}))
	return "\n".join(lines) + "\n"


func _serialize_stmt(name: String, value: Variant) -> String:
	return name + " = " + _serialize_value(value, {})


func _emit_named(v: Variant, named: Array) -> void:
	if typeof(v) != TYPE_DICTIONARY or not v.get("__comp", false):
		return
	for pname in v["props"].keys():
		var pv = v["props"][pname]
		if typeof(pv) == TYPE_ARRAY:
			for e in pv:
				_emit_named(e, named)
		else:
			_emit_named(pv, named)
	var sn = str(v.get("__stmt", ""))
	if sn != "" and sn != "root":
		named.append([sn, v])


func _serialize_value(v: Variant, depth: Dictionary) -> String:
	if v == null:
		return "null"
	match typeof(v):
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT, TYPE_FLOAT:
			return _num_str(v)
		TYPE_STRING:
			return '"' + _escape_str(v) + '"'
		TYPE_ARRAY:
			var parts: Array = []
			for e in v:
				parts.append(_serialize_value(e, depth))
			return "[" + ", ".join(parts) + "]"
		TYPE_DICTIONARY:
			if v.get("__comp", false):
				return _serialize_comp(v, depth)
			if v.get("__actions") != null:
				return _serialize_action_value(v)
			var parts: Array = []
			for k in v.keys():
				parts.append(str(k) + ": " + _serialize_value(v[k], depth))
			return "{" + ", ".join(parts) + "}"
	return "null"


func _serialize_comp(c: Dictionary, depth: Dictionary) -> String:
	var sn = str(c.get("__stmt", ""))
	if sn != "" and sn != "root" and not depth.has(sn):
		return sn  # emitted as its own statement
	var props: Array = lib.prop_order.get(c["type"], [])
	var argstrs: Array = []
	var last := -1
	for i in range(props.size()):
		if c["props"].has(props[i]):
			last = i
	for i in range(props.size()):
		if i > last:
			break
		var pv = c["props"].get(props[i])
		argstrs.append(_serialize_value(pv, depth))
	return c["type"] + "(" + ", ".join(argstrs) + ")"


func _serialize_action_value(v: Dictionary) -> String:
	var parts: Array = []
	for a in v.get("__actions", []):
		var astrs: Array = []
		for arg in a.get("args", []):
			astrs.append(_serialize_value(arg, {}))
		parts.append("@" + str(a["action"]) + "(" + ", ".join(astrs) + ")")
	if parts.size() == 1:
		return parts[0]
	return "Action([" + ", ".join(parts) + "])"


static func _num_str(v: Variant) -> String:
	if v is int:
		return str(v)
	var f: float = v
	if f == floorf(f) and absf(f) < 1e15:
		return str(int(f))
	return str(f)


static func _escape_str(s: String) -> String:
	return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t")
