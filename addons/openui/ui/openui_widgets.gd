class_name OpenUIWidgets
extends RefCounted

## Custom-drawn native Control widgets: vector icons, confetti celebration,
## shimmering streaming skeleton, and a full SVG primitive canvas.

const UITheme = preload("res://addons/openui/ui/openui_theme.gd")


# ---------------------------------------------------------------------------
# Crisp procedural vector icon — zero external assets.
# ---------------------------------------------------------------------------

class OpenUIIcon extends Control:
	var icon_name := "star"
	var icon_color := Color("#FFD466")

	func _init(iname := "star", color := Color("#FFD466"), px := 20.0) -> void:
		icon_name = iname
		icon_color = color
		custom_minimum_size = Vector2(px, px)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var c := Vector2(w * 0.5, h * 0.5)
		var r := minf(w, h) * 0.5
		var col := icon_color
		match icon_name:
			"star":
				var pts := PackedVector2Array()
				for i in range(10):
					var ang := -PI * 0.5 + i * PI / 5.0
					var rr := r * (0.95 if i % 2 == 0 else 0.42)
					pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
				draw_colored_polygon(pts, col)
			"check":
				var pts := PackedVector2Array([
					c + Vector2(-r * 0.7, 0), c + Vector2(-r * 0.15, r * 0.55), c + Vector2(r * 0.75, -r * 0.55)])
				draw_polyline(pts, col, r * 0.28, true)
			"alert":
				var pts := PackedVector2Array([
					c + Vector2(0, -r * 0.9), c + Vector2(r * 0.85, r * 0.65), c + Vector2(-r * 0.85, r * 0.65)])
				draw_colored_polygon(pts, col)
				draw_line(c + Vector2(0, -r * 0.35), c + Vector2(0, r * 0.15), Color(UITheme.INSET), r * 0.16, true)
				draw_circle(c + Vector2(0, r * 0.4), r * 0.09, Color(UITheme.INSET))
			"bolt":
				var pts := PackedVector2Array([
					c + Vector2(r * 0.15, -r * 0.9), c + Vector2(-r * 0.45, r * 0.12),
					c + Vector2(-r * 0.02, r * 0.12), c + Vector2(-r * 0.2, r * 0.9),
					c + Vector2(r * 0.5, -r * 0.1), c + Vector2(r * 0.05, -r * 0.1)])
				draw_colored_polygon(pts, col)
			"plane":
				var pts := PackedVector2Array([
					c + Vector2(r * 0.9, -r * 0.85), c + Vector2(-r * 0.7, r * 0.05),
					c + Vector2(-r * 0.1, r * 0.15), c + Vector2(-r * 0.35, r * 0.85),
					c + Vector2(-r * 0.05, r * 0.55), c + Vector2(r * 0.28, r * 0.35)])
				draw_colored_polygon(pts, col)
			"rocket":
				draw_circle(c + Vector2(0, -r * 0.25), r * 0.32, col)
				var fins := PackedVector2Array([
					c + Vector2(-r * 0.32, r * 0.1), c + Vector2(-r * 0.55, r * 0.75), c + Vector2(-r * 0.1, r * 0.45)])
				draw_colored_polygon(fins, col)
				var fins2 := PackedVector2Array([
					c + Vector2(r * 0.32, r * 0.1), c + Vector2(r * 0.55, r * 0.75), c + Vector2(r * 0.1, r * 0.45)])
				draw_colored_polygon(fins2, col)
				var flame := PackedVector2Array([
					c + Vector2(-r * 0.16, r * 0.5), c + Vector2(0, r * 0.95), c + Vector2(r * 0.16, r * 0.5)])
				draw_colored_polygon(flame, Color("#E59822"))
			"satellite":
				draw_rect(Rect2(c - Vector2(r * 0.22, r * 0.22), Vector2(r * 0.44, r * 0.44)), col)
				draw_rect(Rect2(c + Vector2(-r * 0.95, -r * 0.12), Vector2(r * 0.55, r * 0.24)), col)
				draw_rect(Rect2(c + Vector2(r * 0.4, -r * 0.12), Vector2(r * 0.55, r * 0.24)), col)
			"heart":
				draw_circle(c + Vector2(-r * 0.26, -r * 0.18), r * 0.32, col)
				draw_circle(c + Vector2(r * 0.26, -r * 0.18), r * 0.32, col)
				var pts := PackedVector2Array([
					c + Vector2(-r * 0.56, -r * 0.05), c + Vector2(r * 0.56, -r * 0.05), c + Vector2(0, r * 0.72)])
				draw_colored_polygon(pts, col)
			"info":
				draw_circle(c, r * 0.9, col)
				draw_line(c + Vector2(0, -r * 0.1), c + Vector2(0, r * 0.5), Color(UITheme.INSET), r * 0.16, true)
				draw_circle(c + Vector2(0, -r * 0.4), r * 0.09, Color(UITheme.INSET))
			"sun":
				draw_circle(c, r * 0.45, col)
				for i in range(8):
					var ang := i * PI / 4.0
					draw_line(c + Vector2(cos(ang), sin(ang)) * r * 0.6,
						c + Vector2(cos(ang), sin(ang)) * r * 0.92, col, r * 0.12, true)
			"moon":
				draw_circle(c, r * 0.8, col)
				draw_circle(c + Vector2(r * 0.35, -r * 0.25), r * 0.65, UITheme.CARD)
			"globe":
				draw_arc(c, r * 0.85, 0, TAU, 32, col, r * 0.1, true)
				draw_arc(c, r * 0.85, 0, TAU, 32, col, r * 0.1, true)
				draw_line(c + Vector2(-r * 0.85, 0), c + Vector2(r * 0.85, 0), col, r * 0.09, true)
				var pts := PackedVector2Array()
				for i in range(33):
					var a := i / 32.0 * TAU
					pts.append(c + Vector2(cos(a) * r * 0.35, sin(a) * r * 0.85))
				draw_polyline(pts, col, r * 0.07, true)
			"camera":
				draw_rect(Rect2(c - Vector2(r * 0.7, r * 0.45), Vector2(r * 1.4, r * 0.95)), col)
				draw_circle(c + Vector2(0, r * 0.03), r * 0.3, UITheme.INSET)
			_:
				# Default: diamond badge.
				var pts := PackedVector2Array([
					c + Vector2(0, -r * 0.85), c + Vector2(r * 0.85, 0),
					c + Vector2(0, r * 0.85), c + Vector2(-r * 0.85, 0)])
				draw_colored_polygon(pts, col)


# ---------------------------------------------------------------------------
# Deterministic confetti burst celebration.
# ---------------------------------------------------------------------------

class OpenUIConfetti extends Control:
	var t := 0.0
	var pieces: Array = []
	var running := true

	func _init() -> void:
		custom_minimum_size = Vector2(0, 130)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.seed = 777
		var palette := [Color("#FFD466"), Color("#93ADFF"), Color("#34D399"), Color("#F0958A"), Color("#E59822")]
		for i in range(90):
			pieces.append({
				"x": rng.randf(), "delay": rng.randf() * 0.5,
				"speed": rng.randf_range(0.35, 0.9),
				"sway": rng.randf_range(12, 42), "phase": rng.randf() * TAU,
				"size": rng.randf_range(3, 7), "rot": rng.randf_range(2, 9),
				"color": palette[i % palette.size()],
				"rect": rng.randf() > 0.4,
			})

	func _process(delta: float) -> void:
		if t < 3.2:
			t += delta
			queue_redraw()

	func _draw() -> void:
		for p in pieces:
			var local := t - float(p["delay"])
			if local <= 0.0:
				continue
			var x := float(p["x"]) * size.x + sin(local * 3.0 + float(p["phase"])) * float(p["sway"])
			var y := -10.0 + local * float(p["speed"]) * size.y * 0.85
			if y > size.y + 12.0:
				continue
			var col: Color = p["color"]
			col.a = clampf(1.0 - local / 3.0, 0.0, 1.0)
			var s := float(p["size"])
			if bool(p["rect"]):
				var sq := PackedVector2Array([
					Vector2(x, y), Vector2(x + s, y + s * 0.4),
					Vector2(x + s * 0.6, y + s * 1.3), Vector2(x - s * 0.4, y + s * 0.9)])
				draw_colored_polygon(sq, col)
			else:
				draw_circle(Vector2(x, y), s * 0.45, col)


# ---------------------------------------------------------------------------
# Shimmering streaming skeleton placeholder.
# ---------------------------------------------------------------------------

class OpenUISkeleton extends Control:
	var t := 0.0
	var lines := 3

	func _init(line_count := 3, height := 0.0) -> void:
		lines = line_count
		custom_minimum_size = Vector2(0, height if height > 0.0 else 20.0 + lines * 22.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(t * 3.2)
		var base = UITheme.SURFACE.lerp(UITheme.HOVER, pulse * 0.55)
		var w := size.x
		var y := 4.0
		for i in range(lines):
			var frac := 1.0 if i < lines - 1 else 0.62
			var rr := Rect2(0, y, w * frac, 13.0)
			draw_rect(rr, base, true)
			y += 21.0


# ---------------------------------------------------------------------------
# SVG primitive canvas — Rect/Circle/Ellipse/Line/Path/Polygon/Polyline/Text.
# ---------------------------------------------------------------------------

class OpenUISvgCanvas extends Control:
	var shapes: Array = []  # evaluated SVG primitive prop dictionaries
	var svg_w := 200.0
	var svg_h := 120.0

	func _init(shape_list: Array, w := 200.0, h := 120.0) -> void:
		shapes = shape_list
		svg_w = w
		svg_h = h
		custom_minimum_size = Vector2(w, h)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for sh in shapes:
			_draw_shape(sh, Transform2D.IDENTITY, 1.0)

	func _col(v: Variant, fallback: Color) -> Color:
		if v == null or str(v) == "" or str(v) == "none":
			return Color(0, 0, 0, 0) if fallback.a < 0.0 else fallback
		var s := str(v)
		if s == "none":
			return Color(0, 0, 0, 0)
		return Color(s)

	func _num(props: Dictionary, key: String, dflt := 0.0) -> float:
		var v = props.get(key, dflt)
		if v == null:
			return dflt
		return float(v)

	func _draw_shape(sh: Dictionary, xf: Transform2D, alpha: float) -> void:
		var props: Dictionary = sh.get("props", {})
		var fill := Color(0, 0, 0, 0)
		if props.get("fill") != null and str(props.get("fill")) != "none" and str(props.get("fill")) != "":
			var fs := str(props.get("fill"))
			if Color.html_is_valid(fs):
				fill = Color(fs)
		elif sh.get("type") in ["Line", "Polyline"]:
			fill = Color(0, 0, 0, 0)
		else:
			fill = UITheme.COBALT_HI
		fill.a *= alpha
		var stroke := Color(0, 0, 0, 0)
		if props.get("stroke") != null and str(props.get("stroke")) != "none":
			if str(props.get("stroke")) != "":
				var ss := str(props.get("stroke"))
				if Color.html_is_valid(ss):
					stroke = Color(ss)
			stroke.a *= alpha
		var sw := _num(props, "strokeWidth", 1.5)
		match str(sh.get("type")):
			"G":
				var gxf := xf * _parse_transform(str(props.get("transform", "")))
				var ga := alpha * (float(props.get("opacity")) if props.get("opacity") != null else 1.0)
				for ch in sh.get("__svg_children", []):
					_draw_shape(ch, gxf, ga)
			"Rect":
				var pos := xf * Vector2(_num(props, "x"), _num(props, "y"))
				var sz := Vector2(_num(props, "width"), _num(props, "height")) * xf.get_scale()
				var rr := Rect2(pos, sz)
				if fill.a > 0.0:
					draw_rect(rr, fill, true, _num(props, "rx", 0.0))
				if stroke.a > 0.0:
					draw_rect(rr, stroke, false, sw)
			"Circle":
				var c := xf * Vector2(_num(props, "cx"), _num(props, "cy"))
				var r := _num(props, "r") * xf.get_scale().x
				if fill.a > 0.0:
					draw_circle(c, r, fill)
				if stroke.a > 0.0:
					draw_arc(c, r, 0, TAU, 48, stroke, sw, true)
			"Ellipse":
				var c := xf * Vector2(_num(props, "cx"), _num(props, "cy"))
				var rx := _num(props, "rx") * xf.get_scale().x
				var ry := _num(props, "ry") * xf.get_scale().y
				var pts := PackedVector2Array()
				for i in range(49):
					var a := i / 48.0 * TAU
					pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
				if fill.a > 0.0:
					draw_colored_polygon(PackedVector2Array(pts.slice(0, 48)), fill)
				if stroke.a > 0.0:
					draw_polyline(pts, stroke, sw, true)
			"Line":
				draw_line(xf * Vector2(_num(props, "x1"), _num(props, "y1")),
					xf * Vector2(_num(props, "x2"), _num(props, "y2")),
					stroke if stroke.a > 0.0 else UITheme.SECONDARY, sw, true)
			"Path":
				var sub := _parse_path(str(props.get("d", "")), xf)
				for part in sub:
					if fill.a > 0.0 and bool(part.get("closed", false)) and part["pts"].size() > 2:
						draw_colored_polygon(part["pts"], fill)
					if stroke.a > 0.0 and part["pts"].size() > 1:
						var pp: PackedVector2Array = part["pts"]
						if bool(part.get("closed", false)):
							pp = pp.duplicate()
							pp.append(pp[0])
						draw_polyline(pp, stroke, sw, true)
					elif fill.a > 0.0 and part["pts"].size() > 2:
						draw_colored_polygon(part["pts"], fill)
			"Polygon", "Polyline":
				var pts := _parse_points(str(props.get("points", "")), xf)
				if sh.get("type") == "Polygon":
					if fill.a > 0.0 and pts.size() > 2:
						draw_colored_polygon(pts, fill)
					if stroke.a > 0.0 and pts.size() > 1:
						var pp := pts.duplicate()
						pp.append(pts[0])
						draw_polyline(pp, stroke, sw, true)
				else:
					if pts.size() > 1:
						draw_polyline(pts, stroke if stroke.a > 0.0 else UITheme.SECONDARY, sw, true)
			"SvgText":
				var pos := xf * Vector2(_num(props, "x"), _num(props, "y"))
				var font := ThemeDB.fallback_font
				var fs := int(_num(props, "size", 13.0))
				var tc := fill
				if tc.a <= 0.0:
					tc = UITheme.SECONDARY
				draw_string(font, pos, str(props.get("text", "")),
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)

	func _parse_transform(s: String) -> Transform2D:
		var xf := Transform2D.IDENTITY
		var re := RegEx.new()
		re.compile("(translate|scale|rotate)\\(([^)]*)\\)")
		for m in re.search_all(s):
			var op := m.get_string(1)
			var nums := _floats(m.get_string(2))
			match op:
				"translate":
					xf = xf.translated(Vector2(nums[0] if nums.size() > 0 else 0.0, nums[1] if nums.size() > 1 else 0.0))
				"scale":
					xf = xf.scaled(Vector2(nums[0] if nums.size() > 0 else 1.0, nums[1] if nums.size() > 1 else (nums[0] if nums.size() > 0 else 1.0)))
				"rotate":
					xf = xf.rotated(deg_to_rad(nums[0] if nums.size() > 0 else 0.0))
		return xf

	func _floats(s: String) -> Array:
		var out: Array = []
		var re := RegEx.new()
		re.compile("-?\\d+\\.?\\d*")
		for m in re.search_all(s):
			out.append(m.get_string().to_float())
		return out

	func _parse_points(s: String, xf: Transform2D) -> PackedVector2Array:
		var nums := _floats(s)
		var pts := PackedVector2Array()
		var i := 0
		while i + 1 < nums.size() + 1:
			pts.append(xf * Vector2(nums[i], nums[i + 1]))
			i += 2
		return pts

	# M/L/H/V/C/Q/Z with line sampling of curves.
	func _parse_path(d: String, xf: Transform2D) -> Array:
		var re := RegEx.new()
		re.compile("([MLHVCQZmlhvcqz])([^MLHVCQZmlhvcqz]*)")
		var out: Array = []
		var pts := PackedVector2Array()
		var cur := Vector2.ZERO
		var start := Vector2.ZERO
		for m in re.search_all(d):
			var cmd := m.get_string(1)
			var nums := _floats(m.get_string(2))
			match cmd.to_upper():
				"M":
					if nums.size() < 2:
						continue
					if pts.size() > 0:
						out.append({"pts": pts, "closed": false})
						pts = PackedVector2Array()
					cur = Vector2(nums[0], nums[1])
					start = cur
					pts.append(xf * cur)
				"L":
					if nums.size() < 2:
						continue
					cur = Vector2(nums[0], nums[1])
					pts.append(xf * cur)
				"H":
					if nums.size() < 1:
						continue
					cur.x = nums[0]
					pts.append(xf * cur)
				"V":
					if nums.size() < 1:
						continue
					cur.y = nums[0]
					pts.append(xf * cur)
				"C":
					# Cubic bezier: c1 c2 end
					var i := 0
					while i + 5 < nums.size() + 1:
						var c1 := Vector2(nums[i], nums[i + 1])
						var c2 := Vector2(nums[i + 2], nums[i + 3])
						var en := Vector2(nums[i + 4], nums[i + 5])
						for step in range(1, 17):
							var tt := step / 16.0
							var p := cur.bezier_interpolate(c1, c2, en, tt)
							pts.append(xf * p)
						cur = en
						i += 6
				"Q":
					var i := 0
					while i + 3 < nums.size() + 1:
						var c1 := Vector2(nums[i], nums[i + 1])
						var en := Vector2(nums[i + 2], nums[i + 3])
						for step in range(1, 17):
							var tt := step / 16.0
							var p := cur.bezier_interpolate(c1, c1, en, tt)
							pts.append(xf * p)
						cur = en
						i += 4
				"Z":
					if pts.size() > 0:
						out.append({"pts": pts, "closed": true})
						pts = PackedVector2Array()
					cur = start
		if pts.size() > 0:
			out.append({"pts": pts, "closed": false})
		return out


# ---------------------------------------------------------------------------
# Procedural placeholder image (when src is not a res:// texture).
# ---------------------------------------------------------------------------

class OpenUIImagePlaceholder extends Control:
	var alt := ""
	var hue_shift := 0.0

	func _init(alt_text := "", px_height := 120.0) -> void:
		alt = alt_text
		custom_minimum_size = Vector2(0, px_height)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(alt_text) & 0x7fffffff
		hue_shift = rng.randf()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var c1 = UITheme.COBALT.darkened(0.3).lerp(UITheme.EMERALD, hue_shift * 0.4)
		var c2 = UITheme.INSET
		# Simple vertical gradient via horizontal strips.
		var steps := 24
		for i in range(steps):
			var frac := i / float(steps - 1)
			var col := c1.lerp(c2, frac)
			draw_rect(Rect2(0, size.y * i / steps, size.x, size.y / steps + 1), col)
		# Horizon glow + mountain silhouette.
		var horizon := size.y * 0.55
		draw_rect(Rect2(0, horizon - 1, size.x, 2), Color(UITheme.GOLD, 0.35))
		var pts := PackedVector2Array()
		pts.append(Vector2(0, size.y))
		var n := 8
		for i in range(n + 1):
			var x := size.x * i / n
			var peak := horizon - sin(float(i) * 2.3 + hue_shift * 9.0) * size.y * 0.16 - size.y * 0.08
			pts.append(Vector2(x, peak))
		pts.append(Vector2(size.x, size.y))
		draw_colored_polygon(pts, Color(UITheme.INSET, 0.85))
		# Alt text.
		if alt != "":
			draw_string(ThemeDB.fallback_font, Vector2(10, size.y - 10), alt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(UITheme.TEXT, 0.75))
		draw_rect(r, Color(UITheme.BORDER), false, 1.0)


# ---------------------------------------------------------------------------
# Live countdown timer with start/pause/reset.
# ---------------------------------------------------------------------------

class OpenUICountdown extends HBoxContainer:
	signal tick(remaining: float)
	signal finished

	var total := 60.0
	var remaining := 60.0
	var running := false
	var label: Label
	var toggle_btn: Button

	func _init(seconds := 60.0) -> void:
		total = seconds
		remaining = seconds
		add_theme_constant_override("separation", 8)
		label = Label.new()
		label.add_theme_font_size_override("font_size", 20)
		label.add_theme_color_override("font_color", UITheme.GOLD)
		label.custom_minimum_size.x = 110
		add_child(label)
		toggle_btn = Button.new()
		toggle_btn.text = "Start"
		toggle_btn.pressed.connect(_toggle)
		add_child(toggle_btn)
		var reset_btn := Button.new()
		reset_btn.text = "Reset"
		reset_btn.pressed.connect(_reset)
		add_child(reset_btn)
		_update_label()

	func _toggle() -> void:
		running = not running
		toggle_btn.text = "Pause" if running else "Start"

	func _reset() -> void:
		running = false
		remaining = total
		toggle_btn.text = "Start"
		_update_label()
		tick.emit(remaining)

	func _process(delta: float) -> void:
		if not running:
			return
		remaining = maxf(0.0, remaining - delta)
		_update_label()
		tick.emit(remaining)
		if remaining <= 0.0:
			running = false
			toggle_btn.text = "Start"
			finished.emit()

	func _update_label() -> void:
		var s := int(ceilf(remaining))
		label.text = "%d:%02d" % [s / 60, s % 60]
