class_name OpenUIEvaluator
extends RefCounted

## OpenUI Lang 1.0 evaluator: program -> canonical result.
## Implements spec 2 (statement kinds, entry, refs/hoisting, orphans), 3
## (coercion, operators, member access, built-ins, custom functions),
## 5.1 (state defaults), 6 (query/mutation result shapes), 8 (recovery).
##
## Component instance = {"__comp": true, "type", "props", "__stmt"}
## Action value      = {"__actions": [{"action", "arg_nodes"}]}
## Binding marker    = {"$binding": "$name"}
## OMIT sentinel     = {"__omit__": true} — evaluates to nothing (left out).

const Parser := preload("res://addons/openui/core/openui_parser.gd")

const OMIT := {"__omit__": true}

var lib

var stmts: Dictionary = {}
var order: Array = []
var values: Dictionary = {}      # memoized statement values
var in_progress: Dictionary = {}
var unresolved: Array = []
var errors: Array = []
var state: Dictionary = {}
var queries: Dictionary = {}     # name -> {tool, args_node, def_node, refresh_node, data}
var mutations: Dictionary = {}   # name -> {tool, args_node, result}
var each_vars: Dictionary = {}
var cur_stmt := ""
var streaming := false
var defaults_mode := false
var dep_collector: Variant = null  # Array collecting $names when set
var _uid_counter := 0


func _init(library = null) -> void:
	lib = library


func _reset() -> void:
	values = {}
	in_progress = {}
	unresolved = []
	errors = []
	queries = {}
	mutations = {}
	each_vars = {}
	cur_stmt = ""
	defaults_mode = false
	dep_collector = null


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

## program = OpenUIParser.parse() result. opts: {streaming, state (persisted)}.
func evaluate(program: Dictionary, opts: Dictionary = {}) -> Dictionary:
	_reset()
	stmts = program["stmts"]
	order = program["order"]
	streaming = opts.get("streaming", false)
	state = opts.get("state", {}).duplicate(true)

	_apply_state_defaults()

	var result := {
		"root": null,
		"errors": [],
		"unresolved": [],
		"orphans": [],
		"incomplete": program.get("incomplete", false),
		"state": {},
		"entry": "",
		"stmts": stmts,
		"order": order,
		"queries": {},
		"mutations": {},
		"tree_values": {},
	}

	if order.is_empty():
		if program.get("had_text", false) and not streaming:
			_err("parse-failed", "", "", "", true)
		result["state"] = state.duplicate(true)
		result["errors"] = errors
		return result

	# Entry resolution (spec 2.2).
	var entry := ""
	var fallback := false
	if stmts.has("root"):
		entry = "root"
	elif lib != null and lib.root != "":
		for nm in order:
			var st: Dictionary = stmts[nm]
			if st["kind"] == "value" and _calls_component(st["ast"], lib.root):
				entry = nm
				fallback = true
				break
	result["entry"] = entry

	# Reachability and orphans (spec 2.3).
	var reachable: Dictionary = {}
	if entry != "":
		reachable = Parser._reachable_set(stmts, entry)
	var orphans: Array = []
	if entry != "" or stmts.has("root"):
		for nm in order:
			if stmts[nm]["kind"] == "value" and not reachable.has(nm):
				orphans.append(nm)
	result["orphans"] = orphans

	var runtime_query_data: Dictionary = opts.get("query_data", {})
	var runtime_mut_results: Dictionary = opts.get("mutation_results", {})

	# Prepare query/mutation info (defaults evaluated at parse).
	for nm in order:
		var st: Dictionary = stmts[nm]
		if st["kind"] == "query":
			var info := _build_query(nm, st)
			if runtime_query_data.has(nm):
				info["data"] = runtime_query_data[nm]
				info["has_data"] = true
			queries[nm] = info
		elif st["kind"] == "mutation":
			var margs: Array = st["ast"].get("args", [])
			mutations[nm] = {
				"tool": _eval(margs[0] if margs.size() > 0 else null, "computed"),
				"args_node": margs[1] if margs.size() > 1 else null,
				"stmt": st,
				"result": runtime_mut_results.get(nm,
					{"status": "idle", "data": null, "error": null}),
			}

	# Evaluate the entry.
	if entry != "":
		cur_stmt = entry
		var v = _eval_stmt(entry)
		if typeof(v) == TYPE_DICTIONARY and v.get("__comp", false):
			result["root"] = summarize(v)
			if fallback:
				var e := _err("no-root", "", "", "", false)
				e["severity"] = "warning"
		else:
			result["root"] = null
			if not streaming:
				_err("no-root", "", "", "", true)
	elif not streaming:
		_err("no-root", "", "", "", true)

	result["queries"] = queries
	result["mutations"] = mutations
	result["tree_values"] = values
	result["errors"] = errors
	result["unresolved"] = unresolved
	result["state"] = state.duplicate(true)
	return result


func _build_query(nm: String, st: Dictionary) -> Dictionary:
	var args: Array = st["ast"].get("args", [])
	var tool = _eval(args[0] if args.size() > 0 else null, null)
	var def_val = _eval(args[2] if args.size() > 2 else null, null)
	return {
		"tool": tool,
		"args_node": args[1] if args.size() > 1 else null,
		"defaults": def_val,
		"refresh_node": args[3] if args.size() > 3 else null,
		"stmt": st,
		"data": def_val,
		"has_data": false,
	}


func _calls_component(ast: Variant, cname: String) -> bool:
	return typeof(ast) == TYPE_DICTIONARY and ast.get("k") == "call" \
		and not ast.get("at", false) and ast.get("name") == cname


func _apply_state_defaults() -> void:
	var protected: Dictionary = {}
	for k in state.keys():
		protected[k] = true  # persisted host state wins over defaults
	var defaulted: Dictionary = {}
	defaults_mode = true
	for nm in order:
		var st: Dictionary = stmts[nm]
		if st["kind"] == "state":
			# Auto-declared (read-as-null) keys still receive their default;
			# user-produced or already-defaulted values are never overwritten.
			if not protected.has(nm) and not defaulted.has(nm):
				var prev := cur_stmt
				cur_stmt = nm
				state[nm] = _eval(st["ast"], null)
				cur_stmt = prev
				defaulted[nm] = true
	defaults_mode = false


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------

func _err(code: String, stmt_id: String, component: String, path: String, fatal: bool, extra: Dictionary = {}) -> Dictionary:
	var e := {
		"source": "parser" if not ["runtime-error", "tool-not-found", "tool-error"].has(code) else "runtime",
		"code": code,
		"statementId": stmt_id,
		"component": component,
		"path": path,
		"fatal": fatal,
		"message": "",
		"hint": "",
	}
	e.merge(extra)
	match code:
		"missing-required", "null-required":
			e["message"] = "missing required field \"%s\"" % path
			e["hint"] = _signature_hint(component)
		"unknown-component":
			e["message"] = "unknown component \"%s\"" % component
			e["hint"] = "Available: " + ", ".join(lib.components) if lib != null else ""
		"unknown-function":
			e["message"] = "unknown function \"%s\"" % component
			e["hint"] = "Available: @" + ", @".join(lib.BUILTIN_FUNCTIONS + lib.functions.keys() + lib.BUILTIN_ACTIONS + lib.action_names) if lib != null else ""
		"type-mismatch":
			e["message"] = "type mismatch at \"%s\"" % path
		"excess-args":
			e["message"] = "too many arguments"
			e["hint"] = _signature_hint(component)
		"no-root":
			e["message"] = "no usable entry"
		"inline-reserved":
			e["message"] = "Query or Mutation used inline"
		"parse-failed":
			e["message"] = "no statements"
	errors.append(e)
	return e


func _signature_hint(component: String) -> String:
	if lib == null or not lib.prop_order.has(component):
		return ""
	var names: Array = []
	var reqs: Array = lib.required.get(component, [])
	for p in lib.prop_order[component]:
		names.append(p + ("*" if reqs.has(p) else ""))
	return "Signature: %s(%s). * marks required" % [component, ", ".join(names)]


# ---------------------------------------------------------------------------
# Expression evaluation
# ---------------------------------------------------------------------------

func _eval_stmt(name: String) -> Variant:
	if not stmts.has(name):
		if not unresolved.has(name):
			unresolved.append(name)
		return OMIT
	if values.has(name):
		return values[name]
	if in_progress.has(name):
		if not unresolved.has(name):
			unresolved.append(name)
		return OMIT
	in_progress[name] = true
	var prev := cur_stmt
	cur_stmt = name
	var st: Dictionary = stmts[name]
	var v: Variant
	match st["kind"]:
		"query":
			v = queries.get(name, {}).get("data")
		"mutation":
			v = mutations.get(name, {}).get("result", {"status": "idle", "data": null, "error": null})
		_:
			v = _eval(st["ast"], "computed")
	if typeof(v) == TYPE_DICTIONARY and v.get("__comp", false) and str(v.get("__stmt", "")) == "":
		v = v.duplicate(true)
		v["__stmt"] = name
	cur_stmt = prev
	in_progress.erase(name)
	values[name] = v
	return v


## A reference resolves to nothing when its statement evaluated to nothing
## (dropped/invalid component propagates OMIT into value positions).


## pos: "value" (direct component-call arg / array element) or "computed".
func _eval(node: Variant, pos: Variant) -> Variant:
	if node == null:
		return null
	if typeof(node) != TYPE_DICTIONARY:
		return node
	match node.get("k"):
		"lit":
			return node["v"]
		"ref":
			return _resolve_ref(str(node["name"]))
		"state":
			return _read_state(str(node["name"]))
		"bind":
			var val = _eval(node["x"], "computed")
			state[node["name"]] = val
			return val
		"arr":
			var out: Array = []
			for item in node["items"]:
				var ev = _eval(item, "value")
				if _is_omit(ev):
					continue
				out.append(ev)
			return out
		"obj":
			var d := {}
			for e in node["entries"]:
				d[e[0]] = _nil_if_omit(_eval(e[1], "computed"))
			return d
		"member":
			var base = _eval(node["base"], "computed")
			return _member(base, str(node["field"]))
		"index":
			var base = _eval(node["base"], "computed")
			var idx = _eval(node["idx"], "computed")
			return _index(base, idx)
		"unary":
			var x = _eval(node["x"], "computed")
			if node["op"] == "!":
				return not _truthy(x)
			return -_to_number(x)
		"binary":
			return _binary(node["op"], node["l"], node["r"])
		"ternary":
			return _eval(node["a"] if _truthy(_eval(node["c"], "computed")) else node["b"], "computed")
		"call":
			return _eval_call(node, pos)
	return null


func _resolve_ref(name: String) -> Variant:
	if name.begins_with("@"):
		return null
	var st: Dictionary = stmts.get(name, {})
	if st.is_empty():
		if not unresolved.has(name):
			unresolved.append(name)
		return OMIT
	if defaults_mode:
		if st["kind"] == "query" or st["kind"] == "mutation":
			return null
		# Plain statements referenced from a default evaluate in defaults mode.
		return _eval_stmt(name)
	return _eval_stmt(name)


func _read_state(name: String) -> Variant:
	if dep_collector != null and dep_collector is Array:
		if not dep_collector.has(name):
			dep_collector.append(name)
	if not state.has(name):
		state[name] = null  # auto-declare
	return state[name]


static func _is_omit(v: Variant) -> bool:
	return typeof(v) == TYPE_DICTIONARY and v.get("__omit__", false)


func _nil_if_omit(v: Variant) -> Variant:
	return null if _is_omit(v) else v


# ---------------------------------------------------------------------------
# Calls
# ---------------------------------------------------------------------------

func _eval_call(node: Dictionary, pos: Variant) -> Variant:
	var cname: String = node["name"]
	if node.get("at", false):
		return _eval_at_call(node, pos)

	if cname == "Query" or cname == "Mutation":
		if pos == "value":
			_err("inline-reserved", cur_stmt, cname, "", false)
			return OMIT
		return null
	if cname == "Action":
		var acts: Array = []
		for a in node["args"]:
			var av = _eval(a, "computed")
			_collect_actions(av, acts)
		return {"__actions": acts}

	if lib != null and lib.has_component(cname):
		return _make_component(cname, node["args"])

	_err("unknown-component", cur_stmt, cname, "", false)
	# Value position drops the element; computed keeps it in the tree but it
	# renders nothing — OMIT satisfies both (it normalizes to null in props).
	return OMIT


func _collect_actions(v: Variant, acts: Array) -> void:
	if typeof(v) == TYPE_DICTIONARY and v.has("__actions"):
		for inner in v["__actions"]:
			acts.append(inner)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_collect_actions(e, acts)


func _eval_at_call(node: Dictionary, pos: Variant) -> Variant:
	var fname: String = node["name"]
	if lib.BUILTIN_ACTIONS.has(fname) or lib.action_names.has(fname):
		if defaults_mode:
			return null  # actions run only in the client
		# Every action call evaluates to an Action of one action.
		return {"__actions": [{"action": fname, "arg_nodes": node["args"]}]}
	if lib.is_builtin_function(fname):
		return _call_builtin(fname, node["args"])
	if lib.functions.has(fname):
		return _call_custom_function(fname, node["args"])
	_err("unknown-function", cur_stmt, fname, "", false)
	return null


func _call_custom_function(fname: String, arg_nodes: Array) -> Variant:
	var fdef: Dictionary = lib.functions[fname]
	var order_p: Array = fdef["params_order"]
	var params: Dictionary = fdef["params"]
	var reqs: Array = fdef["required"]

	var vals: Array = []
	var invalid_required := false
	for i in range(arg_nodes.size()):
		var av = _eval(arg_nodes[i], "computed")
		if i >= order_p.size():
			_err("excess-args", cur_stmt, "@" + fname, "", false)
			continue  # extra args dropped
		var pname: String = order_p[i]
		var ps: Dictionary = params.get(pname, {})
		var lit_err = _check_literal(arg_nodes[i], ps, reqs.has(pname))
		if lit_err != "":
			_err(lit_err, cur_stmt, "@" + fname, "/" + pname, false)
			if reqs.has(pname):
				invalid_required = true
			vals.append(null)
			continue
		if _is_omit(av):
			av = null
		if av == null and reqs.has(pname):
			invalid_required = true  # null required at runtime -> call is null, no error
			vals.append(null)
			continue
		if not _type_ok(av, ps):
			# Known only at runtime: report a runtime-error, same recovery.
			if not streaming:
				_err("runtime-error", cur_stmt, "@" + fname, "/" + pname, false)
			if reqs.has(pname):
				invalid_required = true
			vals.append(null)
			continue
		vals.append(av)
	for i in range(arg_nodes.size(), order_p.size()):
		var pname: String = order_p[i]
		if reqs.has(pname):
			_err("missing-required", cur_stmt, "@" + fname, "/" + pname, false)
			invalid_required = true
	if invalid_required:
		return null
	if defaults_mode:
		return null  # library functions run only in the client
	var impl: Callable = lib.function_impls.get(fname, Callable())
	var ret: Variant = null
	if impl.is_valid():
		ret = impl.call(vals)
	var rt: Dictionary = fdef.get("returns", {})
	if not _type_ok(ret, rt):
		_err("runtime-error", cur_stmt, "@" + fname, "", false)
		return null
	return ret


## Literal-argument check: returns "" or an error code.
func _check_literal(node: Variant, ps: Dictionary, required: bool) -> String:
	if typeof(node) != TYPE_DICTIONARY:
		return ""
	if node.get("k") != "lit":
		return ""  # only literal args are checked at parse time
	var v = node["v"]
	if v == null:
		return "null-required" if required else ""
	return "" if _type_ok(v, ps) else "type-mismatch"


func _type_ok(v: Variant, ps: Dictionary) -> bool:
	if ps.is_empty():
		return true
	var t = ps.get("type")
	if t == null:
		return true
	match str(t):
		"string":
			return typeof(v) == TYPE_STRING
		"number":
			return typeof(v) in [TYPE_INT, TYPE_FLOAT]
		"boolean":
			return typeof(v) == TYPE_BOOL
		"array":
			return typeof(v) == TYPE_ARRAY
		"object":
			return typeof(v) == TYPE_DICTIONARY and not v.get("__comp", false)
	return true


# ---------------------------------------------------------------------------
# Component construction + schema validation (spec 8.2/8.4)
# ---------------------------------------------------------------------------

func _make_component(cname: String, arg_nodes: Array) -> Variant:
	var plist: Array = lib.prop_order[cname]
	var pschema: Dictionary = lib.prop_schema[cname]
	var reqs: Array = lib.required[cname]
	var props := {}
	var drop := false

	# Bindable props take the $var marker, not the value.
	var bindables: Dictionary = lib.bindable.get(cname, {})

	var arg_vals: Array = []
	for i in range(arg_nodes.size()):
		if i < plist.size() and bindables.has(plist[i]) \
				and typeof(arg_nodes[i]) == TYPE_DICTIONARY and arg_nodes[i].get("k") == "state":
			arg_vals.append({"$binding": arg_nodes[i]["name"]})
		else:
			arg_vals.append(_eval(arg_nodes[i], "value"))

	if arg_nodes.size() > plist.size():
		_err("excess-args", cur_stmt, cname, "/%s" % plist[plist.size() - 1], false)

	for i in range(plist.size()):
		var pname: String = plist[i]
		var ps: Dictionary = pschema[pname]
		var is_req: bool = reqs.has(pname)
		if i >= arg_vals.size():
			if is_req:
				_err("missing-required", cur_stmt, cname, "/" + pname, false)
				drop = true
			continue
		var v = arg_vals[i]
		var was_omit := _is_omit(v)
		if was_omit:
			v = null
		if v == null:
			if is_req:
				if was_omit and streaming:
					continue  # unresolved-ref null: wait for stream end
				_err("null-required" if not was_omit or not streaming else "missing-required",
					cur_stmt, cname, "/" + pname, false)
				drop = true
			continue  # null skips an optional argument
		# A two-way binding marker satisfies a $binding prop directly.
		if typeof(v) == TYPE_DICTIONARY and v.has("$binding"):
			props[pname] = v
			continue
		# Type / slot checks.
		var bad := false
		if lib.slot_props.get(cname, {}).has(pname):
			var slot: Dictionary = lib.slot_props[cname][pname]
			var fixed := _fix_slot(v, slot["allowed"], pname)
			if fixed[0]:
				bad = true
			else:
				props[pname] = fixed[1]
		elif lib.action_props.get(cname, {}).has(pname):
			if not (typeof(v) == TYPE_DICTIONARY and v.has("__actions")) \
					and not (typeof(v) == TYPE_ARRAY):
				bad = true
			else:
				props[pname] = v
		elif lib.restricted_action_props.get(cname, {}).has(pname):
			if typeof(v) == TYPE_DICTIONARY and v.has("__actions"):
				props[pname] = v
			else:
				bad = true
		elif not _type_ok(v, ps) or not _enum_ok(v, ps):
			bad = true
		else:
			props[pname] = v
		if bad:
			_err("type-mismatch", cur_stmt, cname, "/" + pname, false)
			if is_req:
				drop = true
	if drop:
		return OMIT
	_uid_counter += 1
	return {"__comp": true, "type": cname, "props": props, "__stmt": "", "__uid": _uid_counter}


## Validate one slot array value. Returns [bad, fixed_value].
func _fix_slot(v: Variant, allowed: Dictionary, pname: String) -> Array:
	if typeof(v) != TYPE_ARRAY:
		return [true, null]  # a bare value where a list is needed
	var out: Array = []
	for e in v:
		if e == null:
			out.append(null)  # explicit nulls are kept and render nothing
		elif typeof(e) == TYPE_DICTIONARY and e.get("__comp", false):
			if allowed.has(e["type"]):
				out.append(e)
			else:
				_err("type-mismatch", cur_stmt, "", "/" + pname, false)
		else:
			_err("type-mismatch", cur_stmt, "", "/" + pname, false)
	return [false, out]


func _enum_ok(v: Variant, ps: Dictionary) -> bool:
	if not ps.has("enum") or streaming:
		return true
	return ps["enum"].has(v)


# ---------------------------------------------------------------------------
# Operators and coercion (spec 3.1-3.3)
# ---------------------------------------------------------------------------

func _binary(op: String, l_node: Variant, r_node: Variant) -> Variant:
	match op:
		"&&":
			var l = _eval(l_node, "computed")
			return _eval(r_node, "computed") if _truthy(l) else l
		"||":
			var l = _eval(l_node, "computed")
			return l if _truthy(l) else _eval(r_node, "computed")
	var l = _eval(l_node, "computed")
	var r = _eval(r_node, "computed")
	match op:
		"+":
			if typeof(l) == TYPE_STRING or typeof(r) == TYPE_STRING:
				return _to_str(l) + _to_str(r)
			return _to_number(l) + _to_number(r)
		"-": return _to_number(l) - _to_number(r)
		"*": return _to_number(l) * _to_number(r)
		"/":
			var d := _to_number(r)
			return 0 if d == 0 else _to_number(l) / d
		"%":
			var d := _to_number(r)
			return 0 if d == 0 else fmod(_to_number(l), d)
		"==": return _loose_eq(l, r)
		"!=": return not _loose_eq(l, r)
		">": return _to_number(l) > _to_number(r)
		"<": return _to_number(l) < _to_number(r)
		">=": return _to_number(l) >= _to_number(r)
		"<=": return _to_number(l) <= _to_number(r)
	return null


func _member(base: Variant, field: String) -> Variant:
	if base == null:
		return null
	if typeof(base) == TYPE_ARRAY:
		if field == "length":
			return base.size()
		# Pluck: field from every element.
		var out: Array = []
		for e in base:
			out.append(_read_field(e, field))
		return out
	return _read_field(base, field)


func _read_field(v: Variant, field: String) -> Variant:
	if v == null:
		return null
	match typeof(v):
		TYPE_DICTIONARY:
			if v.get("__comp", false):
				return null  # member access on an element gives null (spec 3.1)
			return v.get(field)
		TYPE_ARRAY:
			if field.is_valid_int():
				var i := field.to_int()
				return v[i] if i >= 0 and i < v.size() else null
			if field == "length":
				return v.size()
			return null
		_:
			return null


func _index(base: Variant, idx: Variant) -> Variant:
	if base == null or idx == null:
		return null
	match typeof(base):
		TYPE_ARRAY:
			var i := int(_to_number(idx))
			return base[i] if i >= 0 and i < base.size() else null
		TYPE_DICTIONARY:
			if base.get("__comp", false):
				return null
			return base.get(str(idx))
	return null


func _to_number(v: Variant) -> Variant:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return v
		TYPE_BOOL:
			return 1 if v else 0
		TYPE_STRING:
			var s = v.strip_edges()
			if s == "":
				return 0
			if s.is_valid_float():
				var f = s.to_float()
				return int(f) if f == floorf(f) and s.find(".") < 0 and s.find("e") < 0 and s.find("E") < 0 else f
			return 0
	return 0


func _truthy(v: Variant) -> bool:
	match typeof(v):
		TYPE_NIL:
			return false
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return v != 0
		TYPE_STRING:
			return v != ""
	return true  # arrays, objects, component instances are truthy


func _to_str(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return ""
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			return Parser._num_str(v)
		TYPE_STRING:
			return v
		TYPE_ARRAY:
			var parts: Array = []
			for e in v:
				parts.append("" if e == null else _to_str(e))
			return ",".join(parts)
	return "[object Object]"


func _loose_eq(a: Variant, b: Variant) -> Variant:
	if a == null and b == null:
		return true
	if a == null or b == null:
		return false
	var ta := typeof(a)
	var tb := typeof(b)
	if ta == tb:
		return a == b
	if ta == TYPE_BOOL:
		return _loose_eq(_to_number(a), b)
	if tb == TYPE_BOOL:
		return _loose_eq(a, _to_number(b))
	if (ta in [TYPE_INT, TYPE_FLOAT] and tb == TYPE_STRING) \
			or (tb in [TYPE_INT, TYPE_FLOAT] and ta == TYPE_STRING):
		return _to_number(a) == _to_number(b)
	return false


# ---------------------------------------------------------------------------
# Built-in functions (spec 3.4, 3.5)
# ---------------------------------------------------------------------------

func _call_builtin(fname: String, arg_nodes: Array) -> Variant:
	var args: Array = []
	for a in arg_nodes:
		args.append(_eval(a, "computed"))
	match fname:
		"Count":
			return args[0].size() if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY else 0
		"First":
			return args[0][0] if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY and args[0].size() > 0 else null
		"Last":
			return args[0][-1] if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY and args[0].size() > 0 else null
		"Sum":
			var s: Variant = 0
			if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY:
				for e in args[0]:
					s = s + _to_number(e)
			return s
		"Avg":
			if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY and args[0].size() > 0:
				var s: float = 0.0
				for e in args[0]:
					s += _to_number(e)
				var r: Variant = s / args[0].size()
				return int(r) if r == floorf(r) else r
			return 0
		"Min", "Max":
			if args.size() > 0 and typeof(args[0]) == TYPE_ARRAY and args[0].size() > 0:
				var best = _to_number(args[0][0])
				for e in args[0]:
					var n = _to_number(e)
					best = min(best, n) if fname == "Min" else max(best, n)
				return best
			return 0
		"Filter":
			return _builtin_filter(args)
		"Sort":
			return _builtin_sort(args)
		"Round", "Abs", "Floor", "Ceil":
			var dec := 0
			if fname == "Round" and args.size() > 1:
				dec = int(_to_number(args[1]))
			return _num_transform(args[0] if args.size() > 0 else null, fname, dec)
		"Each":
			return _builtin_each(arg_nodes)
	return null


func _builtin_filter(args: Array) -> Variant:
	var arr = args[0] if args.size() > 0 else null
	if typeof(arr) != TYPE_ARRAY:
		return []
	var field = str(args[1]) if args.size() > 1 else ""
	var op = str(args[2]) if args.size() > 2 else "=="
	var want = args[3] if args.size() > 3 else null
	var out: Array = []
	for e in arr:
		var fv = e if field == "" else _get_path(e, field)
		if _filter_match(fv, op, want):
			out.append(e)
	return out


func _filter_match(fv: Variant, op: String, want: Variant) -> bool:
	match op:
		"==": return _loose_eq(fv, want)
		"!=": return not _loose_eq(fv, want)
		">": return _to_number(fv) > _to_number(want)
		"<": return _to_number(fv) < _to_number(want)
		">=": return _to_number(fv) >= _to_number(want)
		"<=": return _to_number(fv) <= _to_number(want)
		"contains": return _to_str(fv).contains(_to_str(want))
	return false


func _get_path(v: Variant, path: String) -> Variant:
	var cur = v
	for part in path.split("."):
		cur = _read_field(cur, part)
		if cur == null:
			return null
	return cur


func _builtin_sort(args: Array) -> Variant:
	var arr = args[0] if args.size() > 0 else null
	if typeof(arr) != TYPE_ARRAY:
		return arr
	var field = str(args[1]) if args.size() > 1 else ""
	var desc = args.size() > 2 and args[2] == "desc"
	var out: Array = arr.duplicate()
	out.sort_custom(func(a, b):
		var av = a if field == "" else _get_path(a, field)
		var bv = b if field == "" else _get_path(b, field)
		var c := _compare_values(av, bv)
		return c < 0 if not desc else c > 0)
	return out


## -1 / 0 / 1, numeric when both parse as numbers, else locale-ish collation.
func _compare_values(a: Variant, b: Variant) -> int:
	var an := _parses_as_number(a)
	var bn := _parses_as_number(b)
	if an and bn:
		var fa := _num_parse(a)
		var fb := _num_parse(b)
		if fa == fb:
			return 0
		return -1 if fa < fb else 1
	var sa := _to_str(a)
	var sb := _to_str(b)
	return _collate(sa, sb)


func _parses_as_number(v: Variant) -> bool:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return true
	if typeof(v) != TYPE_STRING:
		return false
	return _num_parse(v) != null


func _num_parse(v: Variant) -> Variant:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return v
	if typeof(v) != TYPE_STRING:
		return null
	var s = v.strip_edges()
	if s == "" or not s.is_valid_float():
		return null
	return s.to_float()


static var _accents := {
	"à": "a", "á": "a", "â": "a", "ä": "a", "ã": "a", "å": "a",
	"è": "e", "é": "e", "ê": "e", "ë": "e",
	"ì": "i", "í": "i", "î": "i", "ï": "i",
	"ò": "o", "ó": "o", "ô": "o", "ö": "o", "õ": "o",
	"ù": "u", "ú": "u", "û": "u", "ü": "u",
	"ñ": "n", "ç": "c", "ý": "y", "ÿ": "y",
}


func _collate(a: String, b: String) -> int:
	var fa := _fold(a)
	var fb := _fold(b)
	if fa != fb:
		return -1 if fa < fb else 1
	# Same base letters: unaccented < accented, lowercase < uppercase.
	var n := maxi(a.length(), b.length())
	for i in range(n):
		var ca = a[i] if i < a.length() else ""
		var cb := b[i] if i < b.length() else ""
		if ca == cb:
			continue
		var ka := _char_key(ca)
		var kb := _char_key(cb)
		for j in range(3):
			if ka[j] != kb[j]:
				return -1 if ka[j] < kb[j] else 1
	return signi(a.length() - b.length())


func _fold(s: String) -> String:
	var out := ""
	for i in range(s.length()):
		var c := s[i]
		out += str(_accents.get(c, c)).to_lower()
	return out


func _char_key(c: String) -> Array:
	var low := _fold(c)
	var accented := 1 if _accents.has(c.to_lower()) else 0
	var upper := 1 if c == c.to_upper() and c != c.to_lower() else 0
	return [low, accented, upper]


func _num_transform(v: Variant, fname: String, dec: int) -> Variant:
	if typeof(v) == TYPE_ARRAY:
		var out: Array = []
		for e in v:
			out.append(_num_transform(e, fname, dec))
		return out
	var n := _to_number(v)
	match fname:
		"Round":
			var m := pow(10.0, dec)
			var r := floorf(n * m + 0.5) / m
			return int(r) if r == floorf(r) else r
		"Abs": return absf(n) if n is float else absi(n)
		"Floor": return int(floorf(n))
		"Ceil": return int(ceilf(n))
	return n


func _builtin_each(arg_nodes: Array) -> Variant:
	if arg_nodes.size() < 3:
		return []
	var arr = _eval(arg_nodes[0], "computed")
	if typeof(arr) != TYPE_ARRAY:
		return []
	var var_name := ""
	if typeof(arg_nodes[1]) == TYPE_DICTIONARY and arg_nodes[1].get("k") == "lit":
		var_name = str(arg_nodes[1]["v"])
	var out: Array = []
	var had := each_vars.has(var_name)
	var old = each_vars.get(var_name)
	for e in arr:
		each_vars[var_name] = e
		var v = _eval(arg_nodes[2], "computed")
		if not _is_omit(v):
			out.append(v)
	if had:
		each_vars[var_name] = old
	else:
		each_vars.erase(var_name)
	return out


# ---------------------------------------------------------------------------
# Summary tree (Appendix B)
# ---------------------------------------------------------------------------

func summarize(v: Variant) -> Variant:
	if v == null or _is_omit(v):
		return null
	match typeof(v):
		TYPE_DICTIONARY:
			if v.get("__comp", false):
				var props := {}
				for pname in v["props"].keys():
					var s = summarize(v["props"][pname])
					if s != null:
						props[pname] = s
				return {"type": v["type"], "props": props}
			if v.has("__actions"):
				return {"actions": _summarize_actions(v["__actions"])}
			if v.has("$binding"):
				return v
			var d := {}
			for k in v.keys():
				d[k] = summarize(v[k])
			return d
		TYPE_ARRAY:
			var out: Array = []
			for e in v:
				out.append(summarize(e))
			return out
	return v


func _summarize_actions(acts: Array) -> Array:
	var out: Array = []
	for a in acts:
		out.append({"action": a["action"], "args": _action_arg_summary(a)})
	return out


## Evaluate action argument ASTs at the current state for the summary.
## Set/Reset/Run name their targets instead of evaluating them (spec 6.3).
func _action_arg_summary(a: Dictionary) -> Array:
	var nodes: Array = a.get("arg_nodes", [])
	match a["action"]:
		"Set":
			var tname = _target_name(nodes[0]) if nodes.size() > 0 else ""
			return [tname, _eval(nodes[1] if nodes.size() > 1 else null, "computed")]
		"Reset":
			var names: Array = []
			for nd in nodes:
				names.append(_target_name(nd))
			return names
		"Run":
			return [_target_name(nodes[0]) if nodes.size() > 0 else ""]
		_:
			var vals: Array = []
			for nd in nodes:
				vals.append(_eval(nd, "computed"))
			return vals


func _target_name(node: Variant) -> String:
	if typeof(node) == TYPE_DICTIONARY:
		if node.get("k") == "state" or node.get("k") == "ref":
			return str(node["name"])
	return ""


# ---------------------------------------------------------------------------
# Validation rules (spec 5.4)
# ---------------------------------------------------------------------------

static func check_rules(rules: Dictionary, value: Variant) -> bool:
	if rules.get("required", false) and _is_empty_value(value):
		return false
	if _is_empty_value(value):
		return true  # every rule except required skips empty values
	var order := ["required", "email", "url", "numeric", "minLength", "maxLength", "min", "max", "pattern"]
	for rname in order:
		if not rules.has(rname) or rname == "required":
			continue
		match rname:
			"email":
				if rules[rname] and not _check_email(value):
					return false
			"url":
				if rules[rname] and not _check_url(value):
					return false
			"numeric":
				if rules[rname] and not _check_numeric(value):
					return false
			"minLength":
				if _value_len(value) < int(rules[rname]):
					return false
			"maxLength":
				if _value_len(value) > int(rules[rname]):
					return false
			"min":
				if _num_for_rule(value) < float(rules[rname]):
					return false
			"max":
				if _num_for_rule(value) > float(rules[rname]):
					return false
			"pattern":
				var re = RegEx.new()
				if re.compile(str(rules[rname])) != OK:
					return false
				if re.search(str(value)) == null:
					return false
	return true


static func _is_empty_value(v: Variant) -> bool:
	match typeof(v):
		TYPE_NIL:
			return true
		TYPE_STRING:
			return v == ""
		TYPE_ARRAY:
			return v.is_empty()
		TYPE_DICTIONARY:
			return v.is_empty()
	return false


static func _value_len(v: Variant) -> int:
	match typeof(v):
		TYPE_STRING:
			return v.length()
		TYPE_ARRAY:
			return v.size()
	return 0


static func _num_for_rule(v: Variant) -> float:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return float(v)
		TYPE_STRING:
			var s = v.strip_edges()
			var re = RegEx.new()
			re.compile("^[+-]?(\\d+\\.?\\d*|\\.\\d+)([eE][+-]?\\d+)?")
			var m := re.search(s)
			return m.get_string().to_float() if m != null else 0.0
	return 0.0


static func _check_email(v: Variant) -> bool:
	var re = RegEx.new()
	re.compile("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
	return typeof(v) == TYPE_STRING and re.search(v) != null


static func _check_url(v: Variant) -> bool:
	var re = RegEx.new()
	re.compile("^[a-zA-Z][a-zA-Z0-9+.-]*://[^\\s/?#]+")
	return typeof(v) == TYPE_STRING and re.search(v) != null


static func _check_numeric(v: Variant) -> bool:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return true
		TYPE_STRING:
			if v.strip_edges() == "":
				return false
			var re = RegEx.new()
			re.compile("^[+-]?(\\d+\\.?\\d*|\\.\\d+)([eE][+-]?\\d+)?")
			return re.search(v.strip_edges()) != null
	return false
