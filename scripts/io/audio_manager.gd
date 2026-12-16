class_name AudioManager
extends Node

## Lightweight procedural spatial/UI audio feedback manager.
## Synthesizes subtle, pleasant observatory feedback tones (click, orb toggle, confirm, test chime)
## and an optional soft deep-space observatory hum with zero external audio asset dependencies.

var mute_all: bool = false
var ui_sounds_enabled: bool = true
var ambient_space_enabled: bool = false
var master_volume: float = 0.70

var _ui_player: AudioStreamPlayer
var _amb_player: AudioStreamPlayer
var _tone_click: AudioStreamWAV
var _tone_orb: AudioStreamWAV
var _tone_chime: AudioStreamWAV
var _amb_stream: AudioStreamWAV


func _ready() -> void:
	_ui_player = AudioStreamPlayer.new()
	_ui_player.name = "UiAudioPlayer"
	add_child(_ui_player)

	_amb_player = AudioStreamPlayer.new()
	_amb_player.name = "AmbientAudioPlayer"
	add_child(_amb_player)

	_tone_click = _synth_tone(640.0, 820.0, 0.055, 0.28)
	_tone_orb = _synth_tone(440.0, 660.0, 0.095, 0.32)
	_tone_chime = _synth_chime()
	_amb_stream = _synth_ambient_loop()


func apply_audio_settings(cfg: Dictionary) -> void:
	mute_all = bool(cfg.get("mute_all", false))
	ui_sounds_enabled = bool(cfg.get("ui_sounds_enabled", true))
	ambient_space_enabled = bool(cfg.get("ambient_space_enabled", false))
	master_volume = clampf(float(cfg.get("master_volume", 0.70)), 0.0, 1.0)
	_sync_volumes()


func _sync_volumes() -> void:
	var eff := 0.0 if mute_all else master_volume
	var db := linear_to_db(maxf(eff, 0.0001))
	if _ui_player != null:
		_ui_player.volume_db = db - 6.0
	if _amb_player != null:
		_amb_player.volume_db = db - 18.0
		if ambient_space_enabled and not mute_all and master_volume > 0.01:
			if not _amb_player.playing:
				_amb_player.stream = _amb_stream
				_amb_player.play()
		elif _amb_player.playing:
			_amb_player.stop()


func play_click() -> void:
	if mute_all or not ui_sounds_enabled or master_volume <= 0.01 or _ui_player == null:
		return
	_ui_player.stream = _tone_click
	_ui_player.play()


func play_orb_toggle() -> void:
	if mute_all or not ui_sounds_enabled or master_volume <= 0.01 or _ui_player == null:
		return
	_ui_player.stream = _tone_orb
	_ui_player.play()


func play_test_chime() -> void:
	if mute_all or master_volume <= 0.01 or _ui_player == null:
		return
	_ui_player.stream = _tone_chime
	_ui_player.play()


static func _synth_tone(f0: float, f1: float, dur_sec: float, amp: float) -> AudioStreamWAV:
	var sr := 22050
	var n := int(round(dur_sec * float(sr)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(maxi(n - 1, 1))
		var freq := lerpf(f0, f1, t)
		phase += TAU * freq / float(sr)
		var env := sin(t * PI) * (1.0 - t * 0.45)
		var s := clampi(int(round(sin(phase) * env * amp * 32767.0)), -32767, 32767)
		pcm[i * 2] = s & 0xFF
		pcm[i * 2 + 1] = (s >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.data = pcm
	return wav


static func _synth_chime() -> AudioStreamWAV:
	var sr := 22050
	var dur := 0.36
	var n := int(round(dur * float(sr)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var ts := float(i) / float(sr)
		var env := exp(-ts * 7.5) * minf(1.0, ts * 90.0)
		var v := (
			sin(TAU * 523.25 * ts) * 0.50
			+ sin(TAU * 659.25 * ts) * 0.32
			+ sin(TAU * 783.99 * ts) * 0.22
		) * env * 0.38
		var s := clampi(int(round(v * 32767.0)), -32767, 32767)
		pcm[i * 2] = s & 0xFF
		pcm[i * 2 + 1] = (s >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.data = pcm
	return wav


static func _synth_ambient_loop() -> AudioStreamWAV:
	var sr := 22050
	var dur := 2.0 # Seamless integer-cycle loop!
	var n := int(round(dur * float(sr)))
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var ts := float(i) / float(sr)
		var v := (
			sin(TAU * 55.0 * ts) * 0.45
			+ sin(TAU * 82.5 * ts) * 0.28
			+ sin(TAU * 110.0 * ts) * 0.18
		) * 0.24
		var s := clampi(int(round(v * 32767.0)), -32767, 32767)
		pcm[i * 2] = s & 0xFF
		pcm[i * 2 + 1] = (s >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = pcm
	return wav
