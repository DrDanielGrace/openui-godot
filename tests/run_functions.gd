extends SceneTree

## Headless test of all extended OpenUI built-in functions.
##
##   Godot --headless --path . --script res://tests/run_functions.gd

const Parser := preload("res://addons/openui/core/openui_parser.gd")
const Evaluator := preload("res://addons/openui/core/openui_evaluator.gd")
const Library := preload("res://addons/openui/core/openui_library.gd")

var lib
var parser
var total := 0
var passed := 0
var failures: Array = []


func _init() -> void:
	lib = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	parser = Parser.new(lib)
	_run_all()
	print("\n%d/%d function checks passing" % [passed, total])
	for f in failures:
		print("  FAIL %s: %s" % [f[0], f[1]])
	quit(0 if passed == total else 1)


func ev(expr: String) -> Variant:
	var prog = parser.parse("x = %s\nroot = x" % expr)
	var e = Evaluator.new(lib)
	var out = e.evaluate(prog)
	return out["tree_values"].get("x")


func check(name: String, expr: String, want: Variant) -> void:
	total += 1
	var got = ev(expr)
	if _eq(got, want):
		passed += 1
	else:
		failures.append([name, "got %s want %s" % [JSON.stringify(got), JSON.stringify(want)]])


func check_true(name: String, expr: String) -> void:
	total += 1
	var got = ev(expr)
	var truthy := false
	match typeof(got):
		TYPE_NIL: truthy = false
		TYPE_BOOL: truthy = got
		TYPE_INT, TYPE_FLOAT: truthy = float(got) != 0.0
		TYPE_STRING: truthy = got != ""
		_: truthy = true
	if truthy:
		passed += 1
	else:
		failures.append([name, "falsy: %s" % JSON.stringify(got)])


func _eq(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return absf(float(a) - float(b)) < 0.0001
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
		if a.size() != b.size():
			return false
		for i in range(a.size()):
			if not _eq(a[i], b[i]):
				return false
		return true
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		if a.size() != b.size():
			return false
		for k in b:
			if not a.has(k) or not _eq(a[k], b[k]):
				return false
		return true
	return a == b


func _run_all() -> void:
	# --- spec 1.0 core ---
	check("Count", "@Count([1,2,3])", 3)
	check("First", "@First([7,8])", 7)
	check("Last", "@Last([7,8])", 8)
	check("Sum", "@Sum([1,2,3])", 6)
	check("Avg", "@Avg([2,4,6])", 4)
	check("Min", "@Min([3,1,2])", 1)
	check("Max", "@Max([3,1,2])", 3)
	check("Filter", "@Filter([1,2,3,4], \"\", \">\", 2)", [3, 4])
	check("Sort-desc", "@Sort([1,3,2], \"\", \"desc\")", [3, 2, 1])
	check("Round", "@Round(2.5)", 3)
	check("Round-dec", "@Round(3.14159, 2)", 3.14)
	check("Abs", "@Abs(-5)", 5)
	check("Floor", "@Floor(2.9)", 2)
	check("Ceil", "@Ceil(2.1)", 3)

	# --- collections ---
	check("Append", "@Append([1,2], 3)", [1, 2, 3])
	check("Prepend", "@Prepend([2,3], 1)", [1, 2, 3])
	check("Concat", "@Concat([1],[2,3])", [1, 2, 3])
	check("Remove", "@Remove([1,2,2,3], 2)", [1, 3])
	check("RemoveAt", "@RemoveAt([1,2,3], 1)", [1, 3])
	check("Update", "@Update([1,2,3], 1, 9)", [1, 9, 3])
	check("Toggle-add", "@Toggle([1,2], 3)", [1, 2, 3])
	check("Toggle-del", "@Toggle([1,2,3], 2)", [1, 3])
	check("Includes", "@Includes([1,2], 2)", true)
	check("Includes-no", "@Includes([1,2], 5)", false)
	check("Find", "@Find([4,5,6], 5)", 5)
	check("IndexOf", "@IndexOf([4,5,6], 5)", 1)
	check("IndexOf-miss", "@IndexOf([4,5,6], 9)", -1)
	check("Take", "@Take([1,2,3,4], 2)", [1, 2])
	check("Slice", "@Slice([1,2,3,4], 1, 3)", [2, 3])
	check("Unique", "@Unique([1,1,2,2,3])", [1, 2, 3])
	check("Reverse", "@Reverse([1,2,3])", [3, 2, 1])
	check("Range", "@Range(4)", [0, 1, 2, 3])
	check("Range-se", "@Range(2, 6)", [2, 3, 4, 5])
	check("Range-step", "@Range(0, 10, 3)", [0, 3, 6, 9])
	check("Pick-count", "@Count(@Pick([1,2,3,4,5], 2))", 2)
	check("Shuffle-count", "@Count(@Shuffle([1,2,3]))", 3)
	check("Flatten", "@Flatten([[1,2],[3,[4]]])", [1, 2, 3, 4])
	check("Chunk", "@Chunk([1,2,3,4,5], 2)", [[1, 2], [3, 4], [5]])

	# --- math / finance / units ---
	check("Pow", "@Pow(2, 10)", 1024)
	check("Sqrt", "@Sqrt(81)", 9)
	check("Random-range", "@Between(@Random(5, 8), 5, 8)", true)
	check("Clamp", "@Clamp(15, 0, 10)", 10)
	check("Clamp-lo", "@Clamp(-3, 0, 10)", 0)
	check("Percent", "@Percent(30, 200)", 15)
	check("Lerp", "@Lerp(0, 100, 0.25)", 25)
	check("Allocate", "@Allocate(100, [1, 3])", [25.0, 75.0])
	check("Payment", "@Round(@Payment(10000, 0.01, 12), 2)", 888.49)
	check("Payment-zero", "@Payment(1200, 0, 12)", 100)
	check("Convert-len", "@Round(@Convert(1, \"mi\", \"km\"), 3)", 1.609)
	check("Convert-mass", "@Convert(1, \"kg\", \"g\")", 1000)
	check("Convert-temp", "@Convert(100, \"c\", \"f\")", 212)
	check("Convert-temp2", "@Convert(32, \"f\", \"c\")", 0)
	check("Convert-speed", "@Round(@Convert(100, \"kmh\", \"mph\"), 1)", 62.1)

	# --- strings / formatting ---
	check("Format-num", "@Format(1234567.5)", "1,234,567.50")
	check("Format-int", "@Format(1234567)", "1,234,567")
	check("Format-pct", "@Format(0.253, \"percent\")", "25%")
	check("Format-compact", "@Format(2400000, \"compact\")", "2.4M")
	check("Format-cur", "@Format(1234.5, \"currency\")", "$1,234.50")
	check("Format-cur-sym", "@Format(1234.5, \"currency\", \"EUR \")", "EUR 1,234.50")
	check("Join", "@Join([\"a\",\"b\"], \"-\")", "a-b")
	check("Plural-1", "@Plural(1, \"plane\")", "plane")
	check("Plural-2", "@Plural(3, \"plane\")", "planes")
	check("Pad", "@Pad(\"42\", 5, \"0\")", "00042")
	check("Upper", "@Upper(\"abc\")", "ABC")
	check("Lower", "@Lower(\"ABC\")", "abc")
	check("Trim", "@Trim(\"  x  \")", "x")
	check("Capitalize", "@Capitalize(\"hello\")", "Hello")
	check("Split", "@Split(\"a,b,c\", \",\")", ["a", "b", "c"])
	check("Replace", "@Replace(\"aaa\", \"a\", \"b\")", "bbb")
	check("Duration", "@Duration(90061)", "1d 1h 1m 1s")
	check("Duration-s", "@Duration(5)", "5s")
	check("Default", "@Default(null, \"fb\")", "fb")
	check("Default-v", "@Default(\"x\", \"fb\")", "x")
	check("MixColor", "@MixColor(\"#000000\", \"#ffffff\", 0.5)", "#808080")

	# --- dates / time ---
	check("AddDays", "@FormatDate(@AddDays(0, 1), \"YYYY-MM-DD\")", "1970-01-02")
	check("FormatDate", "@FormatDate(0, \"YYYY-MM-DD HH:mm\")", "1970-01-01 00:00")
	check("AddMonths", "@FormatDate(@AddMonths(0, 14), \"YYYY-MM-DD\")", "1971-03-01")
	check("AddMonths-clip", "@FormatDate(@AddMonths(1704067200, 1), \"YYYY-MM-DD\")", "2024-02-01")
	check("DaysBetween", "@DaysBetween(0, 86400 * 10)", 10)
	check("MonthsBetween", "@MonthsBetween(0, @AddMonths(0, 7))", 7)
	check("StartOf-month", "@FormatDate(@StartOf(1704153600, \"month\"), \"YYYY-MM-DD\")", "2024-01-01")
	check("StartOf-day", "@FormatDate(@StartOf(1704153600 + 3600 * 13, \"day\"), \"YYYY-MM-DD HH:mm\")", "2024-01-02 00:00")
	check_true("Now", "@Now()")
	check_true("Today", "@Today()")

	# --- analytics ---
	check("GroupBy-count", "@Count(@GroupBy([{\"t\":\"a\"},{\"t\":\"b\"},{\"t\":\"a\"}], \"t\").a)", 2)
	check("Pivot", "@Pivot([{\"k\":\"x\",\"v\":1},{\"k\":\"y\",\"v\":2},{\"k\":\"x\",\"v\":3}], \"k\", \"v\")", [{"key": "x", "value": 4}, {"key": "y", "value": 2}])
	check("Pivot-count", "@Pivot([{\"k\":\"x\",\"v\":1},{\"k\":\"x\",\"v\":3}], \"k\", \"v\", \"count\")", [{"key": "x", "value": 2}])
	check("Top", "@Top([3,1,4,1,5,9,2,6], 3)", [9, 6, 5])
	check("Between", "@Between(5, 1, 10)", true)
	check("Between-no", "@Between(15, 1, 10)", false)
	check("Bucket", "@Bucket(27, 10)", 20)
	check("Cumulative", "@Cumulative([1,2,3])", [1, 3, 6])
	check("MovingAvg", "@MovingAvg([2,4,6,8], 2)", [2, 3, 5, 7])
	check("Change", "@Change([10, 15, 12])", [5, -3])
	check("Change-pct", "@Round(@First(@Change([100, 150], \"pct\")), 1)", 50)
	check("Histogram-sum", "@Sum(@Histogram([1,2,3,4,5], 2).counts)", 5)
	check("Stats-avg", "@Stats([1,2,3,4]).avg", 2.5)
	check("Stats-count", "@Stats([1,2,3,4]).count", 4)
	check("Stats-minmax", "@Stats([3,1,4]).min", 1)

	# --- composition sanity ---
	check("nested", "@Join(@Reverse(@Split(\"a-b-c\", \"-\")), \"+\")", "c+b+a")
	check("each-collection", "@Each(@Range(3), \"i\", i * 2)", [0, 2, 4])
