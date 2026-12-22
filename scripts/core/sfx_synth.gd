extends Node
#Otro robadísimo

## Lightweight procedural audio synthesizer (Autoload: SfxSynth).
## Generates tactile wooden clicks, piece snaps, fumble thuds, and coin chimes with zero asset dependencies.

const SAMPLE_RATE: int = 22050

var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _next_player_idx: int = 0
var muted: bool = true


func _ready() -> void:
	for i in range(8):
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)

	_streams["pickup"] = _make_click(420.0, 0.045, 0.35)
	_streams["drop"] = _make_click(210.0, 0.06, 0.35)
	_streams["snap"] = _make_chord([523.25, 659.25, 783.99], 0.14, 0.4)
	_streams["fumble"] = _make_sweep(260.0, 145.0, 0.12, 0.25)
	_streams["buy"] = _make_chord([440.0, 554.37, 880.0], 0.18, 0.35)
	_streams["complete"] = _make_arpeggio([523.25, 659.25, 783.99, 1046.5], 0.55, 0.45)


func play(sfx_name: String, pitch_jitter: float = 0.06) -> void:
	if muted or not _streams.has(sfx_name):
		return
	var p: AudioStreamPlayer = _players[_next_player_idx]
	_next_player_idx = (_next_player_idx + 1) % _players.size()
	p.stream = _streams[sfx_name]
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	p.play()


func _make_click(freq: float, duration: float, amp: float) -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * 55.0)
		var sample: float = (sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 2.3 * t) * 0.3) * env * amp
		var s16: int = clampi(int(sample * 32767.0), -32767, 32767)
		data.encode_s16(i * 2, s16)
	return _build_wav(data)


func _make_sweep(f0: float, f1: float, duration: float, amp: float) -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase: float = 0.0
	for i in range(count):
		var u: float = float(i) / float(max(count - 1, 1))
		var freq: float = lerpf(f0, f1, u)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = (1.0 - u) * (1.0 - u)
		var sample: float = sin(phase) * env * amp
		data.encode_s16(i * 2, clampi(int(sample * 32767.0), -32767, 32767))
	return _build_wav(data)


func _make_chord(freqs: Array, duration: float, amp: float) -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = minf(t * 90.0, 1.0) * exp(-t * 16.0)
		var acc: float = 0.0
		for f in freqs:
			acc += sin(TAU * float(f) * t)
		var sample: float = (acc / float(max(freqs.size(), 1))) * env * amp
		data.encode_s16(i * 2, clampi(int(sample * 32767.0), -32767, 32767))
	return _build_wav(data)


func _make_arpeggio(freqs: Array, duration: float, amp: float) -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var step: float = duration / float(max(freqs.size(), 1))
	for i in range(count):
		var t: float = float(i) / float(SAMPLE_RATE)
		var acc: float = 0.0
		for idx in range(freqs.size()):
			var local_t: float = t - float(idx) * step * 0.65
			if local_t >= 0.0:
				var env: float = minf(local_t * 60.0, 1.0) * exp(-local_t * 7.5)
				acc += sin(TAU * float(freqs[idx]) * local_t) * env
		var sample: float = (acc / 2.2) * amp
		data.encode_s16(i * 2, clampi(int(sample * 32767.0), -32767, 32767))
	return _build_wav(data)


func _build_wav(pcm16: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm16
	return wav
