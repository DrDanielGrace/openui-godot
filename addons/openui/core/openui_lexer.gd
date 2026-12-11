class_name OpenUILexer
extends RefCounted

## OpenUI Lang 1.0 source preparation and tokenization.
## Implements spec 1.2 (markers, fences, comments, trimming), 1.4 (statement
## boundaries incl. multiline ternaries), 4 (implicit closing of the pending
## tail), and 1.3 (lexical elements). Lexing never fails.

const OPEN_BRACKETS := {"(": ")", "[": "]", "{": "}"}
const VALUE_ENDERS := ["num", "str", "kw", "ident", "state", "rparen", "rbracket"]


# ---------------------------------------------------------------------------
# 1.2 Source preparation
# ---------------------------------------------------------------------------

## Strip ]]>openui: marker lines. A mid-line "content" marker starts a new line.
static func strip_markers(text: String) -> String:
	var lines := text.split("\n")
	var out: Array = []
	for line in lines:
		var cur := line
		var idx := cur.find("]]>openui:content")
		if idx > 0:
			# A content marker in the middle of a line starts a new line there.
			var before = cur.substr(0, idx)
			var after = cur.substr(idx)
			if before.strip_edges() != "":
				out.append(before)
			cur = after
		if cur.begins_with("]]>openui:"):
			# Marker line: keep any text after an inline content marker only when
			# it is not a bare marker line.
			continue
		out.append(cur)
	return "\n".join(out)


## True when the line begins a statement: "name =" shape.
static func _starts_statement(line: String) -> bool:
	var s := line.strip_edges(true, false)
	if s == "":
		return false
	var i := 0
	var c := s[i]
	if c != "$" and c != "_" and not _is_alpha(c):
		return false
	i += 1
	while i < s.length() and _is_ident_char(s[i]):
		i += 1
	while i < s.length() and (s[i] == " " or s[i] == "\t"):
		i += 1
	return i < s.length() and s[i] == "=" and (i + 1 >= s.length() or s[i + 1] != "=")


static func _is_alpha(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z")


static func _is_digit(c: String) -> bool:
	return c >= "0" and c <= "9"


static func _is_ident_char(c: String) -> bool:
	return _is_alpha(c) or _is_digit(c) or c == "_"


## Toggle-track an unescaped double quote inside a line, starting from `in_s`.
static func _scan_dq(line: String, in_s: bool, scan_all: bool) -> bool:
	if not scan_all:
		return in_s
	var i := 0
	while i < line.length():
		var c := line[i]
		if c == "\\":
			i += 2
			continue
		if c == '"':
			in_s = not in_s
		i += 1
	return in_s


## Extract the program out of markdown code fences (spec 1.2 step 1).
static func extract_fences(text: String) -> String:
	var lines := text.split("\n")
	var in_fence := false
	var in_dq := false       # inside a double-quoted string
	var out_depth := 0       # bracket depth of outside-block code
	var blocks: Array = []   # {tag, lines:[]}
	var outside: Array = []
	var cur_tag := ""
	var cur_lines: Array = []

	for line in lines:
		var fence_line := false
		var opens := false
		var tag := ""
		var code_rest := ""
		if not in_dq and line.begins_with("```"):
			# Inline code (backticks close again on the same line) is not a fence.
			var rest = line.substr(3)
			if rest.find("```") < 0:
				fence_line = true
				opens = not in_fence
				if opens:
					var j := 0
					while j < rest.length() and rest[j] != " " and rest[j] != "\t":
						j += 1
					tag = rest.substr(0, j)
					code_rest = rest.substr(j).strip_edges()
				in_fence = not in_fence

		if fence_line:
			if opens:
				cur_tag = tag
				cur_lines = []
				if code_rest != "":
					cur_lines.append(code_rest)
					in_dq = _scan_dq(code_rest, in_dq, true)
			else:
				blocks.append({"tag": cur_tag, "lines": cur_lines})
				cur_tag = ""
				cur_lines = []
			continue

		if in_fence:
			cur_lines.append(line)
			in_dq = _scan_dq(line, in_dq, true)
		else:
			outside.append(line)
			# Outside blocks a double-quoted string may open only on a statement
			# line (or inside an already-open bracket continuation).
			var code_line := in_dq or out_depth > 0 or _starts_statement(line)
			if code_line:
				var di := 0
				var i := 0
				while i < line.length():
					var c := line[i]
					if in_dq:
						if c == "\\":
							i += 2
							continue
						if c == '"':
							in_dq = false
					elif c == '"':
						in_dq = true
					elif OPEN_BRACKETS.has(c):
						di += 1
					elif OPEN_BRACKETS.values().has(c):
						di = max(0, di - 1)
					i += 1
				out_depth = di

	if in_fence:
		# Unterminated block runs to the end of the text.
		blocks.append({"tag": cur_tag, "lines": cur_lines})

	if blocks.is_empty():
		return text

	# Does a block's first code line (after comment lines) start a statement?
	var prog_in_blocks := false
	for b in blocks:
		var found := false
		for l in b["lines"]:
			var t = l.strip_edges()
			if t == "" or t.begins_with("//") or t.begins_with("#"):
				continue
			if _starts_statement(l):
				prog_in_blocks = true
			found = true
			break
		if found or prog_in_blocks:
			break

	if prog_in_blocks:
		var parts: Array = []
		for b in blocks:
			if b["tag"] == "openui-js":
				continue
			parts.append("\n".join(b["lines"]))
		return "\n".join(parts)

	var out_text := "\n".join(outside)
	for l in outside:
		if _starts_statement(l):
			return out_text
	# No statements anywhere outside; fall back to block contents.
	var parts2: Array = []
	for b in blocks:
		if b["tag"] == "openui-js":
			continue
		parts2.append("\n".join(b["lines"]))
	return "\n".join(parts2)


## Strip // and # comments (not inside strings) and trim (spec 1.2 steps 2-3).
static func strip_comments(text: String) -> String:
	var out := ""
	var in_q := ""   # '"' or "'"
	var i := 0
	var n := text.length()
	while i < n:
		var c := text[i]
		if in_q != "":
			out += c
			if c == "\\" and i + 1 < n:
				out += text[i + 1]
				i += 2
				continue
			if c == in_q:
				in_q = ""
			i += 1
			continue
		if c == '"' or c == "'":
			in_q = c
			out += c
			i += 1
			continue
		if c == "/" and i + 1 < n and text[i + 1] == "/":
			while i < n and text[i] != "\n":
				i += 1
			continue
		if c == "#":
			while i < n and text[i] != "\n":
				i += 1
			continue
		out += c
		i += 1
	return out.strip_edges()


static func prepare(text: String) -> String:
	return strip_comments(extract_fences(strip_markers(text)))


# ---------------------------------------------------------------------------
# 1.4 Statement splitting
# ---------------------------------------------------------------------------

## Split prepared text into statements at boundary newlines.
## Returns [{ "text": String, "complete": bool }] — the last entry is the
## pending tail (complete=false) when the text does not end with a newline.
static func split_statements(text: String) -> Array:
	var out: Array = []
	var n := text.length()
	var start := 0
	var in_q := ""
	var depth: Array = []          # open bracket chars
	var ternary: Array = []        # "q" (waiting ':') or "operand" (waiting value)
	var i := 0
	while i < n:
		var c := text[i]
		if in_q != "":
			if c == "\\":
				i += 2
				continue
			if c == in_q:
				in_q = ""
			i += 1
			continue
		if c == '"' or c == "'":
			in_q = c
			i += 1
			continue
		if OPEN_BRACKETS.has(c):
			depth.append(c)
			if not ternary.is_empty() and ternary.back() == "operand":
				ternary.pop_back()   # bracket group begins the ':' operand
			i += 1
			continue
		if OPEN_BRACKETS.values().has(c):
			if not depth.is_empty() and OPEN_BRACKETS[depth.back()] == c:
				depth.pop_back()
			i += 1
			continue
		if depth.is_empty():
			if c == "?":
				ternary.append("q")
			elif c == ":":
				if not ternary.is_empty() and ternary.back() == "q":
					ternary[ternary.size() - 1] = "operand"
			elif c == "\n":
				var continues := false
				if not ternary.is_empty():
					continues = true
				else:
					# Rule 3: next line's first non-whitespace token is '?'.
					var j := i + 1
					while j < n and (text[j] == " " or text[j] == "\t" or text[j] == "\r"):
						j += 1
					if j < n and text[j] == "?":
						continues = true
				if not continues:
					out.append({"text": text.substr(start, i - start), "complete": true})
					start = i + 1
			elif not ternary.is_empty() and ternary.back() == "operand":
				# A token starts the ':' operand; consume until the ternary is
				# resolved. Any value-starting token completes the operand.
				if c != " " and c != "\t" and c != "\r":
					if _operand_start(c):
						ternary.pop_back()
		i += 1

	if start < n:
		var tail = text.substr(start)
		out.append({"text": tail, "complete": false})
	elif out.is_empty():
		out.append({"text": "", "complete": false})
	return out


static func _operand_start(c: String) -> bool:
	# A ':' operand begins with a value token: literal char, ident, unary, or
	# an opening bracket. Operators that continue the expression do not end it.
	return not ["=", "+", "*", "/", "%", "&", "|", ">", "<", ")", "]", "}", ",", ".", ":", "?"].has(c)


# ---------------------------------------------------------------------------
# Implicit closing of the pending tail (spec 4, rule 2)
# ---------------------------------------------------------------------------

## Returns {text, needed} — the tail with an unterminated string closed and
## unclosed brackets closed in reverse order.
static func implicit_close(tail: String) -> Dictionary:
	var in_q := ""
	var stack: Array = []
	var i := 0
	var n := tail.length()
	while i < n:
		var c := tail[i]
		if in_q != "":
			if c == "\\":
				if i + 1 >= n:
					# Mid-escape at the end: complete the escape first.
					tail += "\\"
					n += 1
				i += 2
				continue
			if c == in_q:
				in_q = ""
			i += 1
			continue
		if c == '"' or c == "'":
			in_q = c
			i += 1
			continue
		if OPEN_BRACKETS.has(c):
			stack.append(c)
		elif OPEN_BRACKETS.values().has(c):
			if not stack.is_empty() and OPEN_BRACKETS[stack.back()] == c:
				stack.pop_back()
			# A closing bracket that does not match is skipped.
		i += 1

	var needed := false
	if in_q != "":
		tail += in_q
		needed = true
	while not stack.is_empty():
		tail += OPEN_BRACKETS[stack.pop_back()]
		needed = true
	return {"text": tail, "needed": needed}


# ---------------------------------------------------------------------------
# 1.3 Tokenizer
# ---------------------------------------------------------------------------

## Token types: num, str, kw (true/false/null), ident, state ($x), at (@x),
## op (operator string), lparen/rparen/lbracket/rbracket/lbrace/rbrace,
## comma, dot, colon, quest, assign, nl, badnum.
static func lex(stmt: String) -> Array:
	var toks: Array = []
	var i := 0
	var n := stmt.length()
	while i < n:
		var c := stmt[i]
		if c == " " or c == "\t":
			i += 1
			continue
		if c == "\r":
			i += 1
			continue
		if c == "\n":
			toks.append({"t": "nl"})
			i += 1
			continue
		if c == '"' or c == "'":
			var r := _lex_string(stmt, i)
			toks.append(r[0])
			i = r[1]
			continue
		if _is_digit(c) or (c == "-" and i + 1 < n and _is_digit(stmt[i + 1]) and not _prev_is_value(toks)):
			var r := _lex_number(stmt, i)
			toks.append(r[0])
			i = r[1]
			continue
		if c == "$" and i + 1 < n and _is_ident_char(stmt[i + 1]):
			var j := i + 1
			while j < n and _is_ident_char(stmt[j]):
				j += 1
			toks.append({"t": "state", "v": stmt.substr(i + 1, j - i - 1)})
			i = j
			continue
		if c == "@" and i + 1 < n and _is_ident_char(stmt[i + 1]):
			var j := i + 1
			while j < n and _is_ident_char(stmt[j]):
				j += 1
			toks.append({"t": "at", "v": stmt.substr(i + 1, j - i - 1)})
			i = j
			continue
		if _is_alpha(c) or c == "_":
			var j := i + 1
			while j < n and _is_ident_char(stmt[j]):
				j += 1
			var word = stmt.substr(i, j - i)
			if word == "true" or word == "false" or word == "null":
				toks.append({"t": "kw", "v": word})
			else:
				toks.append({"t": "ident", "v": word})
			i = j
			continue
		# Two-char operators.
		var two = stmt.substr(i, 2) if i + 1 < n else ""
		if ["==", "!=", ">=", "<=", "&&", "||"].has(two):
			toks.append({"t": "op", "v": two})
			i += 2
			continue
		match c:
			"&":
				toks.append({"t": "op", "v": "&&"})
			"|":
				toks.append({"t": "op", "v": "||"})
			"=", ">", "<", "+", "-", "*", "/", "%", "!":
				toks.append({"t": "op", "v": c})
			"(":
				toks.append({"t": "lparen"})
			")":
				toks.append({"t": "rparen"})
			"[":
				toks.append({"t": "lbracket"})
			"]":
				toks.append({"t": "rbracket"})
			"{":
				toks.append({"t": "lbrace"})
			"}":
				toks.append({"t": "rbrace"})
			",":
				toks.append({"t": "comma"})
			".":
				toks.append({"t": "dot"})
			":":
				toks.append({"t": "colon"})
			"?":
				toks.append({"t": "quest"})
			_:
				pass  # A character that matches no rule is skipped.
		i += 1
	return toks


static func _prev_is_value(toks: Array) -> bool:
	if toks.is_empty():
		return false
	var t: String = toks.back()["t"]
	return VALUE_ENDERS.has(t)


static func _lex_string(s: String, i: int) -> Array:
	var q := s[i]
	i += 1
	var out := ""
	var n := s.length()
	while i < n:
		var c := s[i]
		if c == "\\" and i + 1 < n:
			var e := s[i + 1]
			if q == '"':
				# JSON escapes.
				match e:
					"n": out += "\n"
					"t": out += "\t"
					"r": out += "\r"
					"b": out += "\b"
					"f": out += "\f"
					'"': out += '"'
					"\\": out += "\\"
					"/": out += "/"
					"u":
						if i + 6 <= n:
							var hex = s.substr(i + 2, 4)
							if hex.is_valid_hex_number():
								out += String.chr(hex.hex_to_int())
								i += 6
								continue
							out += "u"
						else:
							out += "u"
					_:
						out += e  # Any other escaped character is kept as is.
			else:
				# Single-quoted strings support only \', \\, \n, \t.
				match e:
					"'": out += "'"
					"\\": out += "\\"
					"n": out += "\n"
					"t": out += "\t"
					_:
						out += "\\" + e
			i += 2
			continue
		if c == q:
			return [{"t": "str", "v": out}, i + 1]
		out += c
		i += 1
	# Unterminated: closed implicitly by the caller's implicit_close.
	return [{"t": "str", "v": out}, i]


static func _lex_number(s: String, i: int) -> Array:
	var start := i
	var n := s.length()
	if s[i] == "-":
		i += 1
	while i < n and _is_digit(s[i]):
		i += 1
	if i < n and s[i] == "." and i + 1 < n and _is_digit(s[i + 1]):
		i += 1
		while i < n and _is_digit(s[i]):
			i += 1
	var bad := false
	if i < n and (s[i] == "e" or s[i] == "E"):
		var j := i + 1
		if j < n and (s[j] == "+" or s[j] == "-"):
			j += 1
		var ds := j
		while j < n and _is_digit(s[j]):
			j += 1
		if j == ds:
			bad = true  # dangling exponent: not a usable number
		i = j
	var tok = {"t": "num", "v": s.substr(start, i - start).to_float()}
	if s.substr(start, i - start).is_valid_int() and s.substr(start, i - start).find(".") < 0:
		tok["v"] = s.substr(start, i - start).to_int()
	if bad:
		tok["t"] = "badnum"
	return [tok, i]
