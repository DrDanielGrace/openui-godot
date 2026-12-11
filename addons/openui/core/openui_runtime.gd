class_name OpenUIRuntime
extends RefCounted

## OpenUI Lang 1.0 reactive runtime (spec 5-6).
## Mounts a program, runs queries, replays interactions (click/type/tool),
## executes actions (@Set/@Reset/@Run/@ToAssistant/@OpenUrl + custom actions),
## and emits host events in the section-6.3 shape.

const Parser := preload("res://addons/openui/core/openui_parser.gd")
const Evaluator := preload("res://addons/openui/core/openui_evaluator.gd")

signal host_event(event: Dictionary)
signal state_changed()

var lib
var parser
var program: Dictionary = {}
var result: Dictionary = {}
var ev

var state: Dictionary = {}          # $name -> value
var state_defaults: Dictionary = {} # $name -> declared default (null if none)
var query_data: Dictionary = {}     # query name -> latest data
var mutation_results: Dictionary = {}
var query_deps: Dictionary = {}     # query name -> [$name read in args]

var tools: Dictionary = {}          # tool name -> canned result
var tool_calls: Array = []          # [{tool, args}]
var events: Array = []              # host events, spec 6.3 shape

var form_fields: Dictionary = {}    # formName -> {field -> {value, componentType}}
var page_fields: Dictionary = {}    # field -> {value, componentType}

var _uid_counter := 0


func _init(library = null) -> void:
	lib = library
	parser = Parser.new(lib)
	ev = Evaluator.new(lib)


func set_tool_result(tool_name: String, value: Variant) -> void:
	tools[tool_name] = value


var _defaults_taken := false


## Mount a program text (batch). Runs all queries once (stream ended).
func mount(text: String) -> Dictionary:
	program = parser.parse(text, true)
	state = {}
	_defaults_taken = false
	return _reevaluate(true)


func mount_stream(chunks: Array) -> Dictionary:
	parser.reset_stream()
	state = {}
	_defaults_taken = false
	for c in chunks:
		program = parser.push_chunk(c)
		_reevaluate_streaming()
	program = parser.end_stream()
	return mount_done()


func _reevaluate_streaming() -> void:
	state = _carry_state()
	ev = Evaluator.new(lib)
	result = ev.evaluate(program, {"streaming": true, "state": state,
		"query_data": query_data, "mutation_results": mutation_results})
	state = result["state"]


func _carry_state() -> Dictionary:
	# Persist user-entered state and form state across parses (spec 5.1).
	return state.duplicate(true)


func mount_done() -> Dictionary:
	return _reevaluate(true)


## Streaming entry points (spec 4): one chunk at a time.
func stream_chunk(chunk: String) -> Dictionary:
	program = parser.push_chunk(chunk)
	_reevaluate_streaming()
	return result


func stream_end() -> Dictionary:
	program = parser.end_stream()
	return _reevaluate(true)


func _reevaluate(run_queries: bool) -> Dictionary:
	ev = Evaluator.new(lib)
	result = ev.evaluate(program, {"streaming": false, "state": state,
		"query_data": query_data, "mutation_results": mutation_results})
	state = result["state"]
	_uid_cache = {}
	_snapshot_defaults()
	if run_queries:
		_run_all_queries()
		# Re-evaluate so references read the fresh query data.
		ev = Evaluator.new(lib)
		result = ev.evaluate(program, {"streaming": false, "state": state,
			"query_data": query_data, "mutation_results": mutation_results})
		state = result["state"]
	return result


func _snapshot_defaults() -> void:
	# Declared defaults for @Reset — captured once, right after the first
	# evaluation, before any user writes.
	if _defaults_taken:
		return
	_defaults_taken = true
	state_defaults = {}
	for nm in program.get("order", []):
		var st: Dictionary = program["stmts"][nm]
		if st["kind"] == "state":
			state_defaults[nm] = state.get(nm)


# ---------------------------------------------------------------------------
# Queries and mutations
# ---------------------------------------------------------------------------

func _run_all_queries() -> void:
	for nm in program.get("order", []):
		var st: Dictionary = program["stmts"][nm]
		if st["kind"] == "query":
			_run_query(nm)


func _query_deps(nm: String) -> Array:
	var info: Dictionary = result.get("queries", {}).get(nm, {})
	var node = info.get("args_node")
	var deps: Array = []
	if node != null:
		var e = Evaluator.new(lib)
		e.stmts = program["stmts"]
		e.state = state
		e.dep_collector = deps
		e._eval(node, "computed")
	return deps


func _eval_args_node(nm: String) -> Variant:
	var info: Dictionary = result.get("queries", {}).get(nm, {})
	var node = info.get("args_node")
	var e = _fresh_eval()
	return e._eval(node, "computed") if node != null else null


func _fresh_eval() -> RefCounted:
	var e = Evaluator.new(lib)
	e.stmts = program["stmts"]
	e.order = program.get("order", [])
	e.state = state
	e.queries = result.get("queries", {})
	e.mutations = result.get("mutations", {})
	return e


func _run_query(nm: String) -> void:
	var e = _fresh_eval()
	var deps: Array = []
	e.dep_collector = deps
	var info: Dictionary = result.get("queries", {}).get(nm, {})
	var args = e._eval(info.get("args_node"), "computed") if info.get("args_node") != null else null
	query_deps[nm] = deps
	_call_tool(str(info.get("tool", "")), args)
	if tools.has(str(info.get("tool", ""))):
		query_data[nm] = tools[str(info.get("tool", ""))]


func _rerun_queries_for(changed_var: String) -> void:
	for nm in query_deps.keys():
		if query_deps[nm].has(changed_var):
			_run_query(nm)


func _run_mutation(nm: String) -> bool:
	var info: Dictionary = result.get("mutations", {}).get(nm, {})
	if info.is_empty():
		return true
	if info["result"].get("status") == "loading":
		return false  # a second run while loading is rejected
	var e = _fresh_eval()
	var args = e._eval(info.get("args_node"), "computed") if info.get("args_node") != null else null
	var tool_name = str(info.get("tool", ""))
	var ok := _call_tool(tool_name, args)
	if ok:
		mutation_results[nm] = {"status": "success", "data": tools[tool_name], "error": null}
	else:
		mutation_results[nm] = {"status": "error", "data": null, "error": "tool-not-found"}
	return ok


func _call_tool(tool_name: String, args: Variant) -> bool:
	if args == null:
		args = {}
	if tools.has(tool_name):
		var call := {"tool": tool_name, "args": args}
		# Consecutive identical calls count once.
		if tool_calls.is_empty() or not _same_call(tool_calls.back(), call):
			tool_calls.append(call)
		return true
	return false


static func _same_call(a: Dictionary, b: Dictionary) -> bool:
	return a.get("tool") == b.get("tool") and _deep_eq(a.get("args"), b.get("args"))


static func _deep_eq(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		if (typeof(a) in [TYPE_INT, TYPE_FLOAT]) and (typeof(b) in [TYPE_INT, TYPE_FLOAT]):
			return float(a) == float(b)
		return false
	match typeof(a):
		TYPE_ARRAY:
			if a.size() != b.size():
				return false
			for i in range(a.size()):
				if not _deep_eq(a[i], b[i]):
					return false
			return true
		TYPE_DICTIONARY:
			if a.size() != b.size():
				return false
			for k in a.keys():
				if not b.has(k) or not _deep_eq(a[k], b[k]):
					return false
			return true
	return a == b


# ---------------------------------------------------------------------------
# Component lookup + form scope
# ---------------------------------------------------------------------------

func _find_comp_by_stmt(stmt_id: String) -> Variant:
	for nm in result.get("tree_values", {}).keys():
		var v = result["tree_values"][nm]
		if nm == stmt_id and typeof(v) == TYPE_DICTIONARY and v.get("__comp", false):
			return v
	return null


func _parent_map() -> Dictionary:
	var map := {}
	var root_v = result.get("tree_values", {}).get(result.get("entry", ""))
	_walk_parents(root_v, null, map, {})
	return map


func _walk_parents(v: Variant, parent: Variant, map: Dictionary, seen: Dictionary) -> void:
	if typeof(v) != TYPE_DICTIONARY and typeof(v) != TYPE_ARRAY:
		return
	if typeof(v) == TYPE_DICTIONARY and v.get("__comp", false):
		var uid = int(v.get("__uid", -1))
		if uid >= 0 and seen.has(uid):
			return
		if uid >= 0:
			seen[uid] = true
		if parent != null and typeof(parent) == TYPE_DICTIONARY and parent.get("__comp", false):
			map[uid] = int(parent.get("__uid", -1))
		for pname in v["props"].keys():
			_walk_parents(v["props"][pname], v, map, seen)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_walk_parents(e, parent, map, seen)
	elif typeof(v) == TYPE_DICTIONARY:
		for k in v.keys():
			_walk_parents(v[k], parent, map, seen)


func _nearest_form(comp: Variant, parents: Dictionary) -> Variant:
	var uid = int(comp.get("__uid", -1))
	while parents.has(uid) and parents[uid] >= 0:
		uid = parents[uid]
		var p = _find_comp_by_uid(uid)
		if typeof(p) == TYPE_DICTIONARY and p.get("type") == "Form":
			return p
	return null


func _find_comp_by_uid(uid: int) -> Variant:
	return _uid_index().get(uid)


var _uid_cache: Dictionary = {}


func _uid_index() -> Dictionary:
	if not _uid_cache.is_empty():
		return _uid_cache
	var root_v = result.get("tree_values", {}).get(result.get("entry", ""))
	_index_uids(root_v, {})
	return _uid_cache


func _index_uids(v: Variant, seen: Dictionary) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		if v.get("__comp", false):
			var uid := int(v.get("__uid", -1))
			if uid >= 0:
				if seen.has(uid):
					return
				seen[uid] = true
				_uid_cache[uid] = v
			for pname in v["props"].keys():
				_index_uids(v["props"][pname], seen)
		elif not v.has("$binding") and not v.has("__actions"):
			for k in v.keys():
				_index_uids(v[k], seen)
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			_index_uids(e, seen)


# ---------------------------------------------------------------------------
# Interactions
# ---------------------------------------------------------------------------

## { "type": [stmt_id, text] } — write into a bound $variable or a form field.
func input_type(stmt_id: String, text: String) -> void:
	var comp = _find_comp_by_stmt(stmt_id)
	if comp != null:
		_input_type_comp(comp, stmt_id, text)


## Renderer entry point for inline components (empty __stmt).
func input_type_uid(uid: int, text: String) -> void:
	var comp = _find_comp_by_uid(uid)
	if comp != null:
		_input_type_comp(comp, "", text)


func _input_type_comp(comp: Variant, stmt_id: String, text: String) -> void:
	var value_prop = comp["props"].get("value")
	var parents := _parent_map()
	if typeof(value_prop) == TYPE_DICTIONARY and value_prop.has("$binding"):
		state[value_prop["$binding"]] = text
		_rerun_queries_for(value_prop["$binding"])
	else:
		var form = _nearest_form(comp, parents)
		var fname = str(comp["props"].get("name", stmt_id))
		var field := {"value": text, "componentType": str(comp["type"]).to_lower()}
		if form != null:
			var form_name = str(form["props"].get("name", ""))
			if not form_fields.has(form_name):
				form_fields[form_name] = {}
			form_fields[form_name][fname] = field
		else:
			page_fields[fname] = field
	_reevaluate(false)


## { "click": stmt_id } — run the component's action(s) in order.
func click(stmt_id: String) -> void:
	var comp = _find_comp_by_stmt(stmt_id)
	if comp != null:
		_click_comp(comp)


## Renderer entry point for inline components (empty __stmt).
func click_uid(uid: int) -> void:
	var comp = _find_comp_by_uid(uid)
	if comp != null:
		_click_comp(comp)


func _click_comp(comp: Variant) -> void:
	var parents := _parent_map()
	var form = _nearest_form(comp, parents)
	var action = comp["props"].get("action")
	if action == null and comp["type"] == "Button":
		# Default action: continue_conversation with the label (spec 6.3).
		_emit("continue_conversation", str(comp["props"].get("label", "")), {}, form)
	elif typeof(action) == TYPE_DICTIONARY and action.has("__actions"):
		_run_actions(action["__actions"], form)
	elif typeof(action) == TYPE_ARRAY:
		for el in action:
			if typeof(el) == TYPE_DICTIONARY and el.has("__actions"):
				_run_actions(el["__actions"], form)
	_reevaluate(false)


func _run_actions(acts: Array, form: Variant) -> void:
	for a in acts:
		if not _run_one_action(a, form):
			break  # a failed mutation stops the remaining actions


func _run_one_action(a: Dictionary, form: Variant) -> bool:
	var nodes: Array = a.get("arg_nodes", [])
	var e = _fresh_eval()
	match str(a["action"]):
		"Set":
			if nodes.size() >= 2:
				var target = str(nodes[0].get("name", ""))
				var val = e._eval(nodes[1], "computed")
				state[target] = val
				_rerun_queries_for(target)
		"Reset":
			for nd in nodes:
				var target = str(nd.get("name", ""))
				state[target] = state_defaults.get(target)
				_rerun_queries_for(target)
		"Run":
			if nodes.size() >= 1:
				var target = str(nodes[0].get("name", ""))
				if result.get("mutations", {}).has(target):
					return _run_mutation(target)  # failure stops remaining
				elif result.get("queries", {}).has(target):
					_run_query(target)  # query refetch never stops
		"ToAssistant":
			var msg = e._eval(nodes[0], "computed") if nodes.size() > 0 else ""
			var params := {}
			if nodes.size() > 1:
				params["context"] = e._eval(nodes[1], "computed")
			_emit("continue_conversation", str(msg), params, form)
		"OpenUrl":
			var url = e._eval(nodes[0], "computed") if nodes.size() > 0 else ""
			_emit("open_url", "", {"url": url}, form)
		_:
			var aname = str(a["action"])
			if lib != null and lib.actions.has(aname):
				var adef: Dictionary = lib.actions[aname]
				var params := {}
				var porder: Array = adef["params_order"]
				var ok := true
				for i in range(porder.size()):
					var av = e._eval(nodes[i], "computed") if i < nodes.size() else null
					var pname: String = porder[i]
					var ps: Dictionary = adef["params"].get(pname, {})
					if av != null and not _action_arg_type_ok(av, ps):
						ok = false  # any invalid arg: the action does nothing
						break
					if av == null and adef["required"].has(pname):
						ok = false
						break
					if av != null or adef["required"].has(pname):
						params[pname] = av
				if ok:
					_emit(aname, "", {"params_any": params}, form)
	return true


static func _action_arg_type_ok(v: Variant, ps: Dictionary) -> bool:
	match str(ps.get("type", "")):
		"string": return typeof(v) == TYPE_STRING
		"number": return typeof(v) in [TYPE_INT, TYPE_FLOAT]
		"boolean": return typeof(v) == TYPE_BOOL
		"array": return typeof(v) == TYPE_ARRAY
		"object": return typeof(v) == TYPE_DICTIONARY
	return true


func _emit(etype: String, msg: String, params: Dictionary, form: Variant) -> void:
	var ev_obj := {
		"type": etype,
		"humanFriendlyMessage": msg,
	}
	if etype == "continue_conversation":
		if params.has("context"):
			ev_obj["params"] = {"context": params["context"]}
	elif etype == "open_url":
		ev_obj["params"] = {"url": params.get("url")}
	elif params.has("params_any"):
		ev_obj["params"] = params["params_any"]
	if form != null:
		var form_name = str(form["props"].get("name", ""))
		ev_obj["formName"] = form_name
		ev_obj["formState"] = {form_name: form_fields.get(form_name, {})}
	else:
		var fs := {}
		for k in state.keys():
			fs[k] = state[k]
		for k in page_fields.keys():
			fs[k] = page_fields[k]
		ev_obj["formState"] = fs
	events.append(ev_obj)
	host_event.emit(ev_obj)
	state_changed.emit()
