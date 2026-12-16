class_name OpenUITheme
extends RefCounted

## Creative Grace "Midnight Flight Deck" theme for Godot 4 controls.
## All colors and StyleBoxes are generated programmatically — no assets.

static var CANVAS = Color("#11151D")
static var INSET = Color("#090C13")
static var CARD = Color("#1A202B")
static var SURFACE = Color("#202736")
static var HOVER = Color("#283145")
static var BORDER = Color(1, 1, 1, 0.10)
static var BORDER_STRONG = Color(1, 1, 1, 0.20)

static var TEXT = Color("#F4F1EB")
static var SECONDARY = Color("#CFD7E7")
static var MUTED = Color("#9BA7BE")

static var COBALT = Color("#3557B7")
static var COBALT_HI = Color("#93ADFF")
static var GOLD = Color("#FFD466")
static var GOLD_DEEP = Color("#E59822")
static var EMERALD = Color("#34D399")
static var WARN = Color("#FFD092")
static var DANGER = Color("#F0958A")
static var RED_ALERT = Color("#E5484D")


const PALETTES := {
	"midnight": {
		"CANVAS": "#11151D", "INSET": "#090C13", "CARD": "#1A202B",
		"SURFACE": "#202736", "HOVER": "#283145",
		"TEXT": "#F4F1EB", "SECONDARY": "#CFD7E7", "MUTED": "#9BA7BE",
		"COBALT": "#3557B7", "COBALT_HI": "#93ADFF", "GOLD": "#FFD466",
		"GOLD_DEEP": "#E59822", "EMERALD": "#34D399", "WARN": "#FFD092",
		"DANGER": "#F0958A", "RED_ALERT": "#E5484D",
		"BORDER_A": 0.10, "BORDER_SA": 0.20,
	},
	"paper": {
		"CANVAS": "#F5F1E8", "INSET": "#EDE7D9", "CARD": "#FFFDF7",
		"SURFACE": "#EFE9DB", "HOVER": "#E4DCC9",
		"TEXT": "#2A2620", "SECONDARY": "#4A4438", "MUTED": "#7D7462",
		"COBALT": "#2C4AA0", "COBALT_HI": "#4466C8", "GOLD": "#9A6E14",
		"GOLD_DEEP": "#B4831E", "EMERALD": "#1E7A55", "WARN": "#A86E1E",
		"DANGER": "#B2402F", "RED_ALERT": "#C93B30",
		"BORDER_A": 0.16, "BORDER_SA": 0.30,
	},
	"emerald": {
		"CANVAS": "#0B1410", "INSET": "#060D0A", "CARD": "#12211A",
		"SURFACE": "#182C22", "HOVER": "#1F382C",
		"TEXT": "#EDF5EF", "SECONDARY": "#C4D8CB", "MUTED": "#8AA695",
		"COBALT": "#1F7A5C", "COBALT_HI": "#4ADE9E", "GOLD": "#FFD466",
		"GOLD_DEEP": "#E59822", "EMERALD": "#34D399", "WARN": "#FFD092",
		"DANGER": "#F0958A", "RED_ALERT": "#E5484D",
		"BORDER_A": 0.12, "BORDER_SA": 0.24,
	},
}

static var theme_name := "midnight"


## Re-points every color static at the named palette. Rebuild themed controls
## afterwards (they read colors at construction/draw time).
static func apply_palette(pname: String) -> void:
	var pal: Dictionary = PALETTES.get(pname, PALETTES["midnight"])
	theme_name = pname if PALETTES.has(pname) else "midnight"
	CANVAS = Color(str(pal["CANVAS"]))
	INSET = Color(str(pal["INSET"]))
	CARD = Color(str(pal["CARD"]))
	SURFACE = Color(str(pal["SURFACE"]))
	HOVER = Color(str(pal["HOVER"]))
	TEXT = Color(str(pal["TEXT"]))
	SECONDARY = Color(str(pal["SECONDARY"]))
	MUTED = Color(str(pal["MUTED"]))
	COBALT = Color(str(pal["COBALT"]))
	COBALT_HI = Color(str(pal["COBALT_HI"]))
	GOLD = Color(str(pal["GOLD"]))
	GOLD_DEEP = Color(str(pal["GOLD_DEEP"]))
	EMERALD = Color(str(pal["EMERALD"]))
	WARN = Color(str(pal["WARN"]))
	DANGER = Color(str(pal["DANGER"]))
	RED_ALERT = Color(str(pal["RED_ALERT"]))
	BORDER = Color(1, 1, 1, float(pal["BORDER_A"]))
	BORDER_STRONG = Color(1, 1, 1, float(pal["BORDER_SA"]))
	if pname == "paper":
		# Dark text on light surfaces needs dark hairlines.
		BORDER = Color(0, 0, 0, float(pal["BORDER_A"]))
		BORDER_STRONG = Color(0, 0, 0, float(pal["BORDER_SA"]))


static func flat(bg: Color, radius: int = 14, border: Color = BORDER, border_w: int = 1,
		shadow: bool = false, content: int = 12) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	if border_w > 0:
		sb.border_color = border
		sb.border_width_left = border_w
		sb.border_width_right = border_w
		sb.border_width_top = border_w
		sb.border_width_bottom = border_w
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 10
		sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = content
	sb.content_margin_right = content
	sb.content_margin_top = content
	sb.content_margin_bottom = content
	return sb


static func accent_bar(color: Color) -> StyleBoxFlat:
	var sb = flat(CARD, 10, BORDER, 1, false, 14)
	sb.border_width_left = 3
	sb.border_color = color
	return sb


static func build() -> Theme:
	var t = Theme.new()
	t.default_font_size = 15

	# Panels / cards.
	t.set_stylebox("panel", "PanelContainer", flat(CARD, 14, BORDER, 1, true, 16))
	t.set_stylebox("panel", "Panel", flat(CARD, 14, BORDER, 1, false, 16))

	# Buttons.
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", TEXT)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", MUTED)
	for pair in [
		["normal", flat(SURFACE, 9, BORDER, 1, false, 12)],
		["hover", flat(HOVER, 9, BORDER_STRONG, 1, false, 12)],
		["pressed", flat(COBALT.darkened(0.25), 9, BORDER_STRONG, 1, false, 12)],
		["focus", flat(Color(0, 0, 0, 0), 9, COBALT_HI, 1, false, 12)],
		["disabled", flat(INSET, 9, BORDER, 1, false, 12)],
	]:
		var sb: StyleBoxFlat = pair[1]
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		t.set_stylebox(pair[0], "Button", sb)

	# LineEdit / TextEdit.
	var le = flat(INSET, 9, BORDER, 1, false, 10)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", flat(INSET, 9, COBALT_HI, 1, false, 10))
	t.set_stylebox("read_only", "LineEdit", flat(INSET, 9, BORDER, 1, false, 10))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_stylebox("normal", "TextEdit", flat(INSET, 9, BORDER, 1, false, 10))
	t.set_stylebox("focus", "TextEdit", flat(INSET, 9, COBALT_HI, 1, false, 10))
	t.set_color("font_color", "TextEdit", TEXT)
	t.set_color("caret_color", "TextEdit", GOLD)
	t.set_color("background_color", "TextEdit", INSET)

	# OptionButton.
	t.set_stylebox("normal", "OptionButton", flat(SURFACE, 9, BORDER, 1, false, 10))
	t.set_stylebox("hover", "OptionButton", flat(HOVER, 9, BORDER_STRONG, 1, false, 10))
	t.set_stylebox("pressed", "OptionButton", flat(HOVER, 9, BORDER_STRONG, 1, false, 10))
	t.set_stylebox("focus", "OptionButton", flat(Color(0, 0, 0, 0), 9, COBALT_HI, 1, false, 10))
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_color("font_hover_color", "OptionButton", TEXT)

	# PopupMenu (for OptionButton popups).
	t.set_stylebox("panel", "PopupMenu", flat(SURFACE, 8, BORDER, 1, true, 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_stylebox("hover", "PopupMenu", flat(HOVER, 4, Color(0, 0, 0, 0), 0, false, 8))
	t.set_stylebox("separator", "PopupMenu", flat(BORDER, 0, Color(0, 0, 0, 0), 0, false, 0))

	# HSlider — cobalt track + gold grabber.
	var track = StyleBoxFlat.new()
	track.bg_color = SURFACE
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	track.corner_radius_top_left = 3
	track.corner_radius_top_right = 3
	track.corner_radius_bottom_left = 3
	track.corner_radius_bottom_right = 3
	var fill = track.duplicate()
	fill.bg_color = COBALT
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var grabber = StyleBoxFlat.new()
	grabber.bg_color = GOLD
	grabber.corner_radius_top_left = 8
	grabber.corner_radius_top_right = 8
	grabber.corner_radius_bottom_left = 8
	grabber.corner_radius_bottom_right = 8
	t.set_icon("grabber", "HSlider", _circle_texture(GOLD, 18))
	t.set_icon("grabber_highlight", "HSlider", _circle_texture(GOLD.lightened(0.2), 18))
	t.set_icon("grabber_disabled", "HSlider", _circle_texture(MUTED, 18))

	# CheckButton — switch track + knob.
	t.set_icon("on", "CheckButton", _switch_texture(true))
	t.set_icon("off", "CheckButton", _switch_texture(false))
	t.set_icon("on_disabled", "CheckButton", _switch_texture(true, 0.4))
	t.set_icon("off_disabled", "CheckButton", _switch_texture(false, 0.4))
	t.set_icon("on_mirror", "CheckButton", _switch_texture(true))
	t.set_icon("off_mirror", "CheckButton", _switch_texture(false))
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_color("font_hover_color", "CheckButton", TEXT)

	# CheckBox.
	t.set_icon("checked", "CheckBox", _check_texture(true))
	t.set_icon("unchecked", "CheckBox", _check_texture(false))
	t.set_color("font_color", "CheckBox", TEXT)

	# TabContainer.
	t.set_stylebox("panel", "TabContainer", flat(CARD, 10, BORDER, 1, false, 10))
	t.set_stylebox("tab_selected", "TabContainer", flat(HOVER, 8, COBALT, 1, false, 10))
	t.set_stylebox("tab_unselected", "TabContainer", flat(SURFACE, 8, BORDER, 1, false, 10))
	t.set_stylebox("tab_hovered", "TabContainer", flat(HOVER, 8, BORDER_STRONG, 1, false, 10))
	t.set_color("font_selected_color", "TabContainer", TEXT)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_color("font_hovered_color", "TabContainer", TEXT)

	# TabBar (Godot 4 splits tabs into TabBar).
	for cls in ["TabBar"]:
		t.set_stylebox("tab_selected", cls, flat(HOVER, 8, COBALT, 1, false, 10))
		t.set_stylebox("tab_unselected", cls, flat(SURFACE, 8, BORDER, 1, false, 10))
		t.set_stylebox("tab_hovered", cls, flat(HOVER, 8, BORDER_STRONG, 1, false, 10))
		t.set_color("font_selected_color", cls, TEXT)
		t.set_color("font_unselected_color", cls, MUTED)

	# ProgressBar — gold fill on deep track.
	var pg_bg = flat(INSET, 6, BORDER, 1, false, 0)
	var pg_fill = flat(GOLD_DEEP, 6, Color(0, 0, 0, 0), 0, false, 0)
	t.set_stylebox("background", "ProgressBar", pg_bg)
	t.set_stylebox("fill", "ProgressBar", pg_fill)
	t.set_color("font_color", "ProgressBar", TEXT)

	# Scrollbars — slim and dark.
	var scroll = StyleBoxFlat.new()
	scroll.bg_color = Color(1, 1, 1, 0.06)
	scroll.corner_radius_top_left = 4
	scroll.corner_radius_top_right = 4
	scroll.corner_radius_bottom_left = 4
	scroll.corner_radius_bottom_right = 4
	scroll.content_margin_left = 6
	scroll.content_margin_right = 6
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, scroll)
		var grabber_sb = StyleBoxFlat.new()
		grabber_sb.bg_color = Color(1, 1, 1, 0.18)
		grabber_sb.corner_radius_top_left = 4
		grabber_sb.corner_radius_top_right = 4
		grabber_sb.corner_radius_bottom_left = 4
		grabber_sb.corner_radius_bottom_right = 4
		t.set_stylebox("grabber", cls, grabber_sb)
		var gh = grabber_sb.duplicate()
		gh.bg_color = Color(1, 1, 1, 0.30)
		t.set_stylebox("grabber_highlight", cls, gh)
		var gp = grabber_sb.duplicate()
		gp.bg_color = COBALT_HI
		t.set_stylebox("grabber_pressed", cls, gp)

	# Labels / rich text.
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.4))
	t.set_color("default_color", "RichTextLabel", SECONDARY)
	t.set_stylebox("normal", "RichTextLabel", flat(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, false, 0))
	t.set_stylebox("focus", "RichTextLabel", flat(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, false, 0))

	# Separators.
	t.set_stylebox("separator", "HSeparator", flat(BORDER, 0, Color(0, 0, 0, 0), 0, false, 0))
	t.set_stylebox("separator", "VSeparator", flat(BORDER, 0, Color(0, 0, 0, 0), 0, false, 0))

	# Tooltip.
	t.set_stylebox("panel", "TooltipPanel", flat(SURFACE, 6, BORDER_STRONG, 1, false, 8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	return t


static func _circle_texture(color: Color, px: int) -> ImageTexture:
	var img = Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c = Vector2(px * 0.5, px * 0.5)
	var r = px * 0.5 - 1.0
	for y in range(px):
		for x in range(px):
			var d = Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d <= r:
				img.set_pixel(x, y, color)
			elif d <= r + 1.0:
				img.set_pixel(x, y, Color(color, (r + 1.0 - d) * color.a))
	return ImageTexture.create_from_image(img)


static func _switch_texture(on: bool, alpha: float = 1.0) -> ImageTexture:
	var w = 44
	var h = 24
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var track_col = (EMERALD if on else SURFACE)
	track_col.a = alpha
	# Rounded track.
	for y in range(h):
		for x in range(w):
			var in_track = false
			if x >= 4 and x <= w - 4:
				in_track = true
			elif Vector2(x - 4.5, y - h * 0.5).length() <= h * 0.5 - 1:
				in_track = true
			elif Vector2(x - (w - 4.5), y - h * 0.5).length() <= h * 0.5 - 1:
				in_track = true
			if in_track:
				img.set_pixel(x, y, track_col)
	# Knob.
	var kx = (w - 12.0) if on else 12.0
	var knob = TEXT
	knob.a = alpha
	for y in range(h):
		for x in range(w):
			var d = Vector2(x + 0.5, y + 0.5).distance_to(Vector2(kx, h * 0.5))
			if d <= 8.5:
				img.set_pixel(x, y, knob)
	return ImageTexture.create_from_image(img)


static func _check_texture(checked: bool) -> ImageTexture:
	var px = 20
	var img = Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var bg = EMERALD if checked else SURFACE
	for y in range(px):
		for x in range(px):
			var rx = mini(x, px - x)
			var ry = mini(y, px - y)
			if rx < 4 and ry < 4 and (4 - rx) * (4 - rx) + (4 - ry) * (4 - ry) > 16:
				continue
			if x < 1 or y < 1 or x >= px - 1 or y >= px - 1:
				img.set_pixel(x, y, BORDER_STRONG)
			else:
				img.set_pixel(x, y, bg)
	if checked:
		for i in range(4):
			for t in range(4, 9):
				img.set_pixel(t + i, 10 + i, Color(0, 0, 0, 0.9))
		for i in range(6):
			for t in range(8, 14):
				img.set_pixel(14 - i, 10 + i, Color(0, 0, 0, 0.9))
	return ImageTexture.create_from_image(img)
