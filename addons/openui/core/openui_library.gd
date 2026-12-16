class_name OpenUILibrary
extends RefCounted

## Loads an OpenUI LibrarySpec JSON.
## Exposes component prop order (JSON key order is preserved by JSON.parse_string),
## bindable $binding<type> props (from signatures), component slots, custom
## functions and custom actions.

var root: String = ""
var components: Array = []          # component names, schema order
var prop_order: Dictionary = {}     # name -> [prop names in order]
var prop_schema: Dictionary = {}    # name -> { prop -> schema dict }
var required: Dictionary = {}       # name -> [required prop names]
var bindable: Dictionary = {}       # name -> { prop -> true }
var slot_props: Dictionary = {}     # name -> { prop -> { "any": bool, "allowed": {name->true} } }
var action_props: Dictionary = {}   # name -> { prop -> true }  ($ref ActionExpression)
var restricted_action_props: Dictionary = {}  # name -> { prop -> [allowed action names] }
var functions: Dictionary = {}      # name -> { params_order, params, required, returns }
var actions: Dictionary = {}        # name -> { params_order, params, required }
var signatures: Dictionary = {}     # component name -> signature text
var function_impls: Dictionary = {} # name -> Callable  (host-supplied)
var action_names: Array = []        # declared custom action names

const BUILTIN_FUNCTIONS := [
	"Count", "First", "Last", "Sum", "Avg", "Min", "Max", "Filter", "Sort",
	"Round", "Abs", "Floor", "Ceil", "Each",
	# Collections
	"Append", "Prepend", "Concat", "Remove", "RemoveAt", "Update", "Toggle",
	"Includes", "Find", "IndexOf", "Take", "Slice", "Unique", "Reverse",
	"Range", "Pick", "Shuffle", "Flatten", "Chunk",
	# Math / finance / units
	"Pow", "Sqrt", "Random", "Clamp", "Percent", "Lerp", "Allocate",
	"Payment", "Convert",
	# Strings / formatting
	"Format", "Join", "Plural", "Pad", "Upper", "Lower", "Trim",
	"Capitalize", "Split", "Replace", "Duration", "Default", "MixColor",
	# Dates / time
	"Now", "Today", "FormatDate", "AddDays", "AddMonths", "DaysBetween",
	"MonthsBetween", "StartOf",
	# Analytics
	"GroupBy", "Pivot", "Top", "Between", "Bucket", "Cumulative",
	"MovingAvg", "Change", "Histogram", "Stats",
]
const BUILTIN_ACTIONS := ["Set", "Reset", "Run", "ToAssistant", "OpenUrl"]
const RESERVED_CALLS := ["Query", "Mutation", "Action"]

var _defs: Dictionary = {}


static func load_from_file(path: String) -> RefCounted:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("OpenUILibrary: cannot open %s" % path)
		return null
	var data: Variant = JSON.parse_string(f.get_as_text())
	return load_from_dict(data)


static func load_from_dict(spec: Variant) -> RefCounted:
	var lib = load("res://addons/openui/core/openui_library.gd").new()
	if typeof(spec) != TYPE_DICTIONARY:
		return lib
	lib.root = str(spec.get("root", ""))
	var schema: Dictionary = spec.get("schema", {})
	lib._defs = schema.get("$defs", {})

	# Components, in schema.properties key order.
	var props_map: Dictionary = schema.get("properties", {})
	for comp_name in props_map.keys():
		lib.components.append(comp_name)
		var ref_name = _ref_name(props_map[comp_name])
		var def: Dictionary = lib._defs.get(ref_name, {})
		var plist: Array = []
		var pschema: Dictionary = {}
		for pname in def.get("properties", {}).keys():
			plist.append(pname)
			pschema[pname] = def["properties"][pname]
		lib.prop_order[comp_name] = plist
		lib.prop_schema[comp_name] = pschema
		lib.required[comp_name] = def.get("required", [])
		lib.bindable[comp_name] = {}
		lib.slot_props[comp_name] = {}
		lib.action_props[comp_name] = {}
		lib.restricted_action_props[comp_name] = {}
		for pname in plist:
			var ps = pschema[pname]
			if typeof(ps) != TYPE_DICTIONARY:
				continue
			# Component slot: array of $refs to components, or direct $ref.
			var allowed: Dictionary = lib._component_refs_of(ps, props_map)
			if not allowed.is_empty():
				lib.slot_props[comp_name][pname] = {"allowed": allowed}
			elif _ref_name(ps) == "ActionExpression":
				lib.action_props[comp_name][pname] = true
			elif ps.has("anyOf"):
				var acts: Array = lib._action_refs_of(ps)
				if not acts.is_empty():
					lib.restricted_action_props[comp_name][pname] = acts

	# Signatures carry $binding markers.
	var comp_meta: Dictionary = spec.get("components", {})
	for comp_name in comp_meta.keys():
		var sig = str(comp_meta[comp_name].get("signature", ""))
		lib.signatures[comp_name] = sig
		for m in sig.split(","):
			var pp := m.strip_edges()
			var ci := pp.find(":")
			if ci < 0:
				continue
			var pname = pp.substr(0, ci).strip_edges().trim_suffix("?")
			if pp.find("$binding") >= 0:
				lib.bindable.get(comp_name, {})[pname] = true

	# Functions.
	for fname in schema.get("functions", {}).keys():
		var fdef: Dictionary = schema["functions"][fname]
		var params: Dictionary = fdef.get("params", {})
		lib.functions[fname] = {
			"params_order": params.get("properties", {}).keys(),
			"params": params.get("properties", {}),
			"required": params.get("required", []),
			"returns": fdef.get("returns", {}),
		}
	# Actions.
	for aname in schema.get("actions", {}).keys():
		var adef: Dictionary = schema["actions"][aname]
		var params: Dictionary = adef.get("params", {})
		lib.actions[aname] = {
			"params_order": params.get("properties", {}).keys(),
			"params": params.get("properties", {}),
			"required": params.get("required", []),
		}
		lib.action_names.append(aname)
	return lib


func has_component(cname: String) -> bool:
	return components.has(cname)


func _component_refs_of(ps: Dictionary, comp_props: Dictionary) -> Dictionary:
	# Returns {component_name -> true} if the schema only references components.
	var allowed: Dictionary = {}
	var item_schema: Variant = null
	if ps.get("type") == "array" and ps.has("items"):
		item_schema = ps["items"]
	elif ps.has("anyOf"):
		item_schema = ps
	if item_schema == null:
		return allowed
	var refs: Array = []
	if typeof(item_schema) == TYPE_DICTIONARY and item_schema.has("anyOf"):
		refs = item_schema["anyOf"]
	elif typeof(item_schema) == TYPE_DICTIONARY and item_schema.has("$ref"):
		refs = [item_schema]
	for r in refs:
		var rn := _ref_name(r)
		if comp_props.has(rn):
			allowed[rn] = true
	return allowed


func _action_refs_of(ps: Dictionary) -> Array:
	var out: Array = []
	for r in ps.get("anyOf", []):
		var rn := _ref_name(r)
		if action_names.has(rn) or BUILTIN_ACTIONS.has(rn) or _defs.has(rn):
			# A $ref to a def that describes an action (e.g. OpenUrl / CopyToClipboard).
			if _defs.has(rn):
				var d: Dictionary = _defs[rn]
				var pp: Dictionary = d.get("properties", {})
				var t = pp.get("type", {})
				if typeof(t) == TYPE_DICTIONARY and t.has("const"):
					var c = str(t["const"])
					out.append(c if c != "open_url" else "OpenUrl")
				else:
					out.append(rn)
			else:
				out.append(rn)
	return out


static func _ref_name(schema: Variant) -> String:
	if typeof(schema) != TYPE_DICTIONARY:
		return ""
	var r = str(schema.get("$ref", ""))
	var i := r.rfind("/")
	return r.substr(i + 1) if i >= 0 else r


func is_builtin_function(fname: String) -> bool:
	# A library MUST NOT register a custom function named like a built-in,
	# but when it does (the conformance fixtures use a custom @Upper), the
	# explicit registration wins so its params checking applies.
	return BUILTIN_FUNCTIONS.has(fname) and not function_impls.has(fname)


func is_action(aname: String) -> bool:
	return BUILTIN_ACTIONS.has(aname) or action_names.has(aname)


func register_function(fname: String, impl: Callable) -> void:
	function_impls[fname] = impl
