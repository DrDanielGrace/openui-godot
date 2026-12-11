class_name OpenUIDemoStreamer
extends Node

## Streams a built-in .oui program token-by-token for the live-reveal effect —
## no API key needed.

signal chunk_received(delta: String)
signal stream_finished(ok: bool)

@export var chars_per_tick = 35
@export var tick_seconds = 0.018

var _text = ""
var _pos = 0
var _t = 0.0
var _active = false


func start(text: String) -> void:
	_text = text
	_pos = 0
	_t = 0.0
	_active = true


func stop() -> void:
	_active = false


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	while _t >= tick_seconds and _pos < _text.length():
		_t -= tick_seconds
		var n = mini(chars_per_tick, _text.length() - _pos)
		chunk_received.emit(_text.substr(_pos, n))
		_pos += n
	if _pos >= _text.length():
		_active = false
		stream_finished.emit(true)
