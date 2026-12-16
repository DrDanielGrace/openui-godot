class_name OpenUICharts
extends RefCounted

## Six pure-Godot anti-aliased vector chart controls drawn with _draw().
## No external chart libraries — crisp Midnight Flight Deck styling.
## Data format: series = [ {name, data:[n..]}, .. ] or flat [n..] (single series).

const UITheme = preload("res://addons/openui/ui/openui_theme.gd")

const C_CARD = Color("#1A202B")
const C_TEXT = Color("#F4F1EB")
const C_SECONDARY = Color("#CFD7E7")
const C_MUTED = Color("#9BA7BE")
const C_GRID = Color(1, 1, 1, 0.07)
const C_AXIS = Color(1, 1, 1, 0.16)
const PALETTE = [Color("#93ADFF"), Color("#FFD466"), Color("#34D399"), Color("#F0958A"), Color("#E59822"), Color("#3557B7")]

const PAD = 14.0
const LABEL_H = 20.0
const AXIS_W = 40.0


static func series_of(raw: Variant) -> Array:
	## Normalizes `series` prop: [{name,data}] or flat [n..] -> [{name:"", data}]
	if typeof(raw) != TYPE_ARRAY:
		return []
	if raw.size() > 0 and typeof(raw[0]) == TYPE_DICTIONARY and raw[0].has("data"):
		return raw
	return [{"name": "", "data": raw}]


static func _num(v: Variant) -> float:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return float(v)
		TYPE_STRING:
			return v.to_float()
	return 0.0


static func _max_value(series: Array) -> float:
	var m = 0.001
	for s in series:
		if typeof(s) == TYPE_DICTIONARY and s.get("data") is Array:
			for v in s["data"]:
				m = max(m, _num(v))
	return m


static func _nice_step(maxv: float, ticks: int = 4) -> float:
	var raw = maxv / ticks
	var mag = pow(10.0, floor(log(max(raw, 0.0001)) / log(10.0)))
	for mult in [1.0, 2.0, 2.5, 5.0, 10.0]:
		if raw <= mag * mult:
			return mag * mult
	return mag * 10.0


class _Base extends Control:
	var chart_title = ""
	var labels: Array = []
	var series: Array = []
	var font: Font

	# Shared helpers (inner classes cannot resolve the outer class name in
	# --script context, so they live on the common base).
	static func _num(v: Variant) -> float:
		match typeof(v):
			TYPE_INT, TYPE_FLOAT:
				return float(v)
			TYPE_STRING:
				return v.to_float()
		return 0.0

	static func _max_value(series: Array) -> float:
		var m = 0.001
		for s in series:
			for v in _data_of(s):
				m = max(m, _num(v))
		return m

	static func _data_of(s: Variant) -> Array:
		# Partial streams can leave non-dict or null-data series entries.
		if typeof(s) == TYPE_DICTIONARY and s.get("data") is Array:
			return s["data"]
		return []

	static func _nice_step(maxv: float, ticks: int = 4) -> float:
		var raw = maxv / ticks
		var mag = pow(10.0, floor(log(max(raw, 0.0001)) / log(10.0)))
		for mult in [1.0, 2.0, 2.5, 5.0, 10.0]:
			if raw <= mag * mult:
				return mag * mult
		return mag * 10.0


	func _init() -> void:
		custom_minimum_size = Vector2(180, 155)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		font = ThemeDB.fallback_font

	func set_data(p_title: String, p_labels: Array, p_series: Array) -> void:
		chart_title = p_title
		labels = p_labels if p_labels != null else []
		series = p_series if p_series != null else []
		queue_redraw()

	func _title_h() -> float:
		return 48.0 if chart_title != "" else 0.0

	func _plot_rect() -> Rect2:
		return Rect2(Vector2(AXIS_W, PAD + _title_h()),
			Vector2(size.x - AXIS_W - PAD, size.y - PAD - _title_h() - LABEL_H))

	func _draw_title() -> void:
		if chart_title != "":
			draw_string(font, Vector2(PAD, PAD + 12), chart_title,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.TEXT)

	func _draw_legend(x0: float) -> void:
		var x = x0
		for i in range(series.size()):
			var s: Dictionary = series[i]
			var name = str(s.get("name", "Series %d" % (i + 1)))
			if name == "":
				continue
			var col: Color = PALETTE[i % PALETTE.size()]
			draw_rect(Rect2(x, size.y - 12, 9, 9), col)
			draw_string(font, Vector2(x + 13, size.y - 4), name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.SECONDARY)
			x += 13 + font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 18

	func _grid_and_y(plot: Rect2, maxv: float) -> void:
		if plot.size.x <= 0 or plot.size.y <= 0:
			return
		var step = _nice_step(maxv)
		var n = ceili(maxv / step)
		for i in range(n + 1):
			var v = step * i
			var y = plot.end.y - (v / maxv) * plot.size.y
			draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), C_GRID, 1.0, true)
			draw_string(font, Vector2(2, y + 4), _fmt(v),
				HORIZONTAL_ALIGNMENT_LEFT, AXIS_W - 6, 10, UITheme.MUTED)

	func _fmt(v: float) -> String:
		return str(int(v)) if v == floorf(v) else ("%.1f" % v)


class OpenUIBarChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var groups = max(1, labels.size())
		var n_series = max(1, series.size())
		var maxv = _max_value(series)
		_grid_and_y(plot, maxv)
		var slot_w = plot.size.x / groups
		var bar_w = min(slot_w * 0.7 / n_series, 44.0)
		for g in range(groups):
			var cx = plot.position.x + slot_w * g + slot_w * 0.5
			for i in range(series.size()):
				var data: Array = _data_of(series[i])
				var v: float = _num(data[g]) if g < data.size() else 0.0
				var h = (v / maxv) * plot.size.y
				var x = cx - (bar_w * n_series) / 2.0 + i * bar_w
				var col: Color = PALETTE[i % PALETTE.size()]
				var rect = Rect2(x, plot.end.y - h, bar_w - 3, h)
				draw_rect(rect, col)
				# Rounded top illusion: brighter cap.
				draw_line(rect.position + Vector2(0, 1),
					rect.position + Vector2(rect.size.x, 1), col.lightened(0.35), 2.0, true)
			if g < labels.size():
				draw_string(font, Vector2(plot.position.x + slot_w * g, size.y - 8),
					str(labels[g]), HORIZONTAL_ALIGNMENT_CENTER, slot_w, 10, UITheme.MUTED)
		draw_line(plot.position, Vector2(plot.position.x, plot.end.y), C_AXIS, 1.0)
		draw_line(Vector2(plot.position.x, plot.end.y), plot.end, C_AXIS, 1.0)
		_draw_legend(AXIS_W)


class OpenUIHorizontalBarChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var groups = max(1, labels.size())
		var n_series = max(1, series.size())
		var maxv = _max_value(series)
		var slot_h = plot.size.y / groups
		var bar_h = min(slot_h * 0.66 / n_series, 26.0)
		for g in range(groups):
			var cy = plot.position.y + slot_h * g + slot_h * 0.5
			var lbl = str(labels[g]) if g < labels.size() else ""
			draw_string(font, Vector2(2, cy + 4), lbl,
				HORIZONTAL_ALIGNMENT_RIGHT, AXIS_W - 8, 10, UITheme.MUTED)
			for i in range(series.size()):
				var data: Array = _data_of(series[i])
				var v: float = _num(data[g]) if g < data.size() else 0.0
				var w = (v / maxv) * (plot.size.x - 70)
				var y = cy - (bar_h * n_series) / 2.0 + i * bar_h
				var col: Color = PALETTE[i % PALETTE.size()]
				draw_rect(Rect2(plot.position.x, y, max(w, 2.0), bar_h - 2), col)
				draw_string(font, Vector2(plot.position.x + w + 6, y + bar_h - 4),
					_fmt(v), HORIZONTAL_ALIGNMENT_LEFT, 60, 10, UITheme.SECONDARY)
		_draw_legend(AXIS_W)


class OpenUILineChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var maxv = _max_value(series)
		_grid_and_y(plot, maxv)
		var groups = max(1, labels.size())
		for i in range(series.size()):
			var data: Array = _data_of(series[i])
			var pts = PackedVector2Array()
			for g in range(groups):
				var v: float = _num(data[g]) if g < data.size() else 0.0
				pts.append(Vector2(
					plot.position.x + (plot.size.x / max(1, groups - 1)) * g if groups > 1 else plot.get_center().x,
					plot.end.y - (v / maxv) * plot.size.y))
			var col: Color = PALETTE[i % PALETTE.size()]
			if pts.size() > 1:
				draw_polyline(pts, col.darkened(0.15), 4.5, true)
				draw_polyline(pts, col, 2.0, true)
			for p in pts:
				draw_circle(p, 4.0, col)
				draw_circle(p, 2.0, UITheme.TEXT)
		for g in range(groups):
			if g < labels.size():
				var x = plot.position.x + (plot.size.x / max(1, groups - 1)) * g if groups > 1 else plot.get_center().x
				draw_string(font, Vector2(x - 40, size.y - 8), str(labels[g]),
					HORIZONTAL_ALIGNMENT_CENTER, 80, 10, UITheme.MUTED)
		_draw_legend(AXIS_W)


class OpenUIAreaChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var maxv = _max_value(series)
		_grid_and_y(plot, maxv)
		var groups = max(1, labels.size())
		for i in range(series.size()):
			var data: Array = _data_of(series[i])
			var pts = PackedVector2Array()
			for g in range(groups):
				var v: float = _num(data[g]) if g < data.size() else 0.0
				pts.append(Vector2(
					plot.position.x + (plot.size.x / max(1, groups - 1)) * g if groups > 1 else plot.get_center().x,
					plot.end.y - (v / maxv) * plot.size.y))
			if pts.is_empty():
				continue
			var col: Color = PALETTE[i % PALETTE.size()]
			var poly = PackedVector2Array(pts)
			poly.append(Vector2(pts[pts.size() - 1].x, plot.end.y))
			poly.append(Vector2(pts[0].x, plot.end.y))
			draw_colored_polygon(poly, Color(col, 0.22))
			if pts.size() > 1:
				draw_polyline(pts, col, 2.0, true)
			for p in pts:
				draw_circle(p, 3.5, col)
		for g in range(groups):
			if g < labels.size():
				var x = plot.position.x + (plot.size.x / max(1, groups - 1)) * g if groups > 1 else plot.get_center().x
				draw_string(font, Vector2(x - 40, size.y - 8), str(labels[g]),
					HORIZONTAL_ALIGNMENT_CENTER, 80, 10, UITheme.MUTED)
		_draw_legend(AXIS_W)


class OpenUIPieChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var center = plot.get_center() + Vector2(-plot.size.x * 0.12, 0)
		var radius = min(plot.size.x, plot.size.y) * 0.42
		var total = 0.0
		var vals: Array = _data_of(series[0]) if series.size() > 0 else []
		for v in vals:
			total += _num(v)
		if total <= 0:
			total = 1.0
		var angle = -PI / 2.0
		for i in range(vals.size()):
			var frac = _num(vals[i]) / total
			var sweep = frac * TAU
			var col: Color = PALETTE[i % PALETTE.size()]
			_draw_wedge(center, radius, angle, angle + sweep, col)
			angle += sweep
		# Donut hole + centered total.
		draw_circle(center, radius * 0.52, UITheme.CARD)
		draw_string(font, center + Vector2(-30, -4), _fmt(total),
			HORIZONTAL_ALIGNMENT_CENTER, 60, 15, UITheme.TEXT)
		draw_string(font, center + Vector2(-30, 14), "TOTAL",
			HORIZONTAL_ALIGNMENT_CENTER, 60, 9, UITheme.MUTED)
		# Side legend with values.
		var lx = center.x + radius + 18
		var ly = center.y - vals.size() * 11.0
		for i in range(vals.size()):
			var col: Color = PALETTE[i % PALETTE.size()]
			draw_rect(Rect2(lx, ly, 9, 9), col)
			var lbl = str(labels[i]) if i < labels.size() else ""
			var txt = "%s  %s" % [lbl, _fmt(_num(vals[i]))]
			draw_string(font, Vector2(lx + 14, ly + 8), txt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.SECONDARY)
			ly += 22

	func _draw_wedge(center: Vector2, radius: float, a0: float, a1: float, col: Color) -> void:
		var segs = max(6, int((a1 - a0) * 24))
		var pts = PackedVector2Array()
		pts.append(center)
		for s in range(segs + 1):
			var a = a0 + (a1 - a0) * s / segs
			pts.append(center + Vector2(cos(a), sin(a)) * radius)
		draw_colored_polygon(pts, col)


class OpenUIRadarChart extends _Base:
	func _draw() -> void:
		_draw_title()
		var plot = _plot_rect()
		var center = plot.get_center()
		var radius = min(plot.size.x, plot.size.y) * 0.40
		var n_axes = max(1, labels.size())
		var maxv = _max_value(series)
		# Concentric spider rings.
		for ring in range(1, 5):
			var r = radius * ring / 4.0
			var ring_pts = PackedVector2Array()
			for i in range(n_axes + 1):
				var a = -PI / 2.0 + TAU * i / n_axes
				ring_pts.append(center + Vector2(cos(a), sin(a)) * r)
			draw_polyline(ring_pts, C_GRID, 1.0, true)
		# Spokes + axis labels.
		for i in range(n_axes):
			var a = -PI / 2.0 + TAU * i / n_axes
			var dir = Vector2(cos(a), sin(a))
			draw_line(center, center + dir * radius, C_AXIS, 1.0)
			var lp = center + dir * (radius + 16)
			draw_string(font, lp + Vector2(-40, -5), str(labels[i]),
				HORIZONTAL_ALIGNMENT_CENTER, 80, 10, UITheme.SECONDARY)
		# Series polygons.
		for s_i in range(series.size()):
			var data: Array = _data_of(series[s_i])
			var pts = PackedVector2Array()
			for i in range(n_axes):
				var a = -PI / 2.0 + TAU * i / n_axes
				var v: float = _num(data[i]) if i < data.size() else 0.0
				pts.append(center + Vector2(cos(a), sin(a)) * radius * (v / maxv))
			if pts.size() < 3:
				continue
			var col: Color = PALETTE[s_i % PALETTE.size()]
			var closed = PackedVector2Array(pts)
			closed.append(pts[0])
			draw_colored_polygon(closed, Color(col, 0.20))
			draw_polyline(closed, col, 2.0, true)
			for p in pts:
				draw_circle(p, 4.0, col)
				draw_circle(p, 1.8, UITheme.TEXT)
		_draw_legend(AXIS_W)


class OpenUIScatterChart extends _Base:
	const SCATTER_BOTTOM = 38.0  # x ticks + axis label + legend need more room
	var x_label = ""
	var y_label = ""

	func _plot_rect() -> Rect2:
		return Rect2(Vector2(AXIS_W, PAD + _title_h()),
			Vector2(size.x - AXIS_W - PAD, size.y - PAD - _title_h() - SCATTER_BOTTOM))
	var hover_idx = -1
	var hover_series = -1

	func set_axis_labels(xl: String, yl: String) -> void:
		x_label = xl
		y_label = yl

	func _points_of(s: Variant) -> Array:
		var out: Array = []
		for e in _data_of(s):
			if typeof(e) == TYPE_ARRAY and e.size() >= 2:
				out.append(Vector2(_num(e[0]), _num(e[1])))
			elif typeof(e) == TYPE_DICTIONARY:
				out.append(Vector2(_num(e.get("x", 0)), _num(e.get("y", 0))))
		return out

	func _draw() -> void:
		_draw_title()
		var rect = _plot_rect()
		if series.is_empty():
			return
		var xmin = INF
		var xmax = -INF
		var ymin = INF
		var ymax = -INF
		for s in series:
			for p in _points_of(s):
				xmin = minf(xmin, p.x)
				xmax = maxf(xmax, p.x)
				ymin = minf(ymin, p.y)
				ymax = maxf(ymax, p.y)
		if xmax - xmin < 0.001:
			xmax = xmin + 1.0
		if ymax - ymin < 0.001:
			ymax = ymin + 1.0
		var xpad = (xmax - xmin) * 0.08
		var ypad = (ymax - ymin) * 0.08
		xmin -= xpad
		xmax += xpad
		ymin -= ypad
		ymax += ypad
		# Gridlines + numeric ticks.
		for i in range(5):
			var frac = i / 4.0
			var y = rect.position.y + rect.size.y * frac
			draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), C_GRID, 1.0)
			var val = ymax - (ymax - ymin) * frac
			draw_string(font, Vector2(rect.position.x - 36, y + 4), _fmt(val),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
		for i in range(5):
			var frac = i / 4.0
			var x = rect.position.x + rect.size.x * frac
			draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), C_GRID, 1.0)
			var val = xmin + (xmax - xmin) * frac
			draw_string(font, Vector2(x - 12, rect.end.y + 13), _fmt(val),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
		# Axis captions.
		if x_label != "":
			draw_string(font, Vector2(rect.end.x - 60, rect.end.y + 26), x_label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.SECONDARY)
		if y_label != "":
			draw_string(font, Vector2(rect.position.x - 36, rect.position.y - 6), y_label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.SECONDARY)
		# Points.
		for s_i in range(series.size()):
			var col: Color = PALETTE[s_i % PALETTE.size()]
			for p in _points_of(series[s_i]):
				var px = rect.position.x + (p.x - xmin) / (xmax - xmin) * rect.size.x
				var py = rect.position.y + rect.size.y - (p.y - ymin) / (ymax - ymin) * rect.size.y
				var pos = Vector2(px, py)
				draw_circle(pos, 5.0, Color(col, 0.35))
				draw_circle(pos, 3.0, col)
				draw_circle(pos, 1.2, UITheme.TEXT)
		_draw_legend(AXIS_W)
