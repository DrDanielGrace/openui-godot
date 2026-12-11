class_name CockpitSFX
extends Node

## Pure-GDScript AudioStreamGenerator cockpit SFX — no audio assets.
## play_click(), play_alert(), play_whoosh(). Muted by default-safe design.

var player: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback
var muted = false


func _ready() -> void:
	var gen = AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.35
	player = AudioStreamPlayer.new()
	player.stream = gen
	add_child(player)
	player.play()
	playback = player.get_stream_playback()


func _tone(freq_a: float, freq_b: float, dur: float, vol = 0.25, slide = 0.0) -> void:
	if muted or playback == null:
		return
	var rate = 22050.0
	var frames = int(dur * rate)
	for i in range(frames):
		var t = i / rate
		var f = lerpf(freq_a, freq_b, minf(1.0, t / maxf(0.001, dur))) if slide > 0.0 else (freq_a if t < dur * 0.5 else freq_b)
		var env_v = 1.0 - (t / dur)
		env_v *= env_v
		var s = sin(TAU * f * t) * vol * env_v
		playback.push_frame(Vector2(s, s))


func play_click() -> void:
	_tone(1400.0, 900.0, 0.045, 0.18)


func play_alert() -> void:
	_tone(680.0, 520.0, 0.5, 0.3)
	_tone(520.0, 680.0, 0.3, 0.22)


func play_whoosh() -> void:
	_tone(220.0, 880.0, 0.4, 0.14, 1.0)


func play_go() -> void:
	# Uplifting C5-E5-G5 launch triad.
	_tone(523.0, 659.0, 0.22, 0.22)
	_tone(659.0, 784.0, 0.3, 0.22)
