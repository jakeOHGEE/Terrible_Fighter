extends Node
## Fight sounds, driven by the sim's events (presentation only: nothing here feeds back).
##
## Every sound is synthesised in code at start-up (no audio files, so the exe doesn't grow):
## short filtered-noise and sine layers with exponential decays, a struck-bell made of
## inharmonic partials, and a crowd made of slowly modulated band-limited noise. Each play
## gets a small random pitch and volume change so repeated punches don't sound identical
## (that randomness is presentation-only; the sim stays deterministic).
##
## To swap in recorded sounds later: put an AudioStream in `_streams[name]` with the same name.

const RATE: int = 22050
const VOICES: int = 12
const CROWD_DB: float = -24.0

var muted: bool = false
var _streams: Dictionary = {}     # name -> AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _crowd: AudioStreamPlayer
var _crowd_boost: float = 0.0     # extra crowd volume (dB) after a big moment, fades out
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _noise_state: int = 12345
var _bell_queue: Array = []       # [seconds until, ...] for the round-end triple bell


func _ready() -> void:
	_rng.seed = 7
	_build_sounds()
	for i: int in VOICES:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_crowd = AudioStreamPlayer.new()
	_crowd.stream = _streams["crowd_loop"]
	_crowd.volume_db = CROWD_DB
	add_child(_crowd)
	_crowd.play()


func _process(delta: float) -> void:
	_crowd_boost = move_toward(_crowd_boost, 0.0, delta * 4.0)
	if _crowd != null:
		_crowd.volume_db = CROWD_DB + _crowd_boost
	for i: int in range(_bell_queue.size() - 1, -1, -1):
		_bell_queue[i] = float(_bell_queue[i]) - delta
		if float(_bell_queue[i]) <= 0.0:
			_bell_queue.remove_at(i)
			play("bell", -3.0, 0.0)


func set_muted(m: bool) -> void:
	muted = m
	AudioServer.set_bus_mute(0, m)


## Plays a sound: `db` volume, `spread` random pitch range (0.06 = +-6%).
func play(name: String, db: float = 0.0, spread: float = 0.06) -> void:
	if not _streams.has(name):
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[name]
	p.volume_db = db + _rng.randf_range(-1.5, 1.0)
	p.pitch_scale = 1.0 + _rng.randf_range(-spread, spread)
	p.play()


func crowd_swell(db: float) -> void:
	_crowd_boost = maxf(_crowd_boost, db)
	play("crowd_roar", -14.0 + db * 0.6, 0.04)


## Maps a sim event to sounds.
func on_event(e: Dictionary, move_is_kick: bool) -> void:
	match String(e["type"]):
		"hit":
			# Hit sounds removed at the user's request (v0.2.21); the crowd still reacts.
			var dmg: float = float(e["damage"])
			if (dmg >= 90.0 or bool(e["counter"])) and dmg >= 80.0:
				crowd_swell(clampf(dmg / 15.0, 4.0, 10.0))
		"whiff":
			play("whoosh_kick" if move_is_kick else "whoosh", -10.0, 0.1)
		"evaded", "pushed":
			play("whoosh", -12.0, 0.12)
		"checked":
			crowd_swell(4.0)
		"caught":
			crowd_swell(3.0)
		"knockdown", "ko", "tko":
			play("knockdown", 0.0, 0.03)
			crowd_swell(12.0 if String(e["type"]) != "knockdown" else 10.0)
		"slipped_down":
			play("knockdown", -6.0, 0.05)
			crowd_swell(4.0)
		"swept":
			if int(e["outcome"]) != 2: # the full fall is "slipped_down" above
				play("knockdown", -12.0, 0.08)
				crowd_swell(3.0)
		"cage":
			play("fence", -6.0, 0.08)
		"round_start":
			play("bell", -3.0, 0.0)
		"round_end", "fight_end":
			if _bell_queue.is_empty():
				play("bell", -3.0, 0.0)
				_bell_queue = [0.35, 0.7]


# =========================================================================== synthesis

func _build_sounds() -> void:
	_streams["punch_light"] = _wav(_mix(0.11, [
		["click", 0.002, 0.25],
		["noise_lp", 0.22, 60.0, 0.6],
		["sine", 165.0, 165.0, 42.0, 0.55],
	]))
	_streams["punch_heavy"] = _wav(_mix(0.26, [
		["click", 0.003, 0.35],
		["noise_lp", 0.14, 26.0, 0.8],
		["sine", 115.0, 58.0, 17.0, 0.95],
	]))
	_streams["body_thud"] = _wav(_mix(0.2, [
		["noise_lp", 0.08, 30.0, 0.6],
		["sine", 88.0, 70.0, 22.0, 0.95],
	]))
	_streams["kick_slap"] = _wav(_mix(0.16, [
		["click", 0.006, 0.6],
		["noise_hp", 0.75, 42.0, 0.85],
		["sine", 140.0, 110.0, 30.0, 0.35],
	]))
	_streams["block"] = _wav(_mix(0.11, [
		["noise_lp", 0.18, 52.0, 0.55],
		["sine", 210.0, 180.0, 60.0, 0.28],
	]))
	_streams["check"] = _wav(_mix(0.14, [
		["click", 0.004, 0.8],
		["noise_hp", 0.6, 70.0, 0.6],
		["sine", 330.0, 300.0, 45.0, 0.45],
	]))
	_streams["whoosh"] = _wav(_mix(0.2, [["swoosh", 0.2, 0.45, 0.3]]))
	_streams["whoosh_kick"] = _wav(_mix(0.3, [["swoosh", 0.3, 0.3, 0.38]]))
	_streams["knockdown"] = _wav(_mix(0.7, [
		["noise_lp", 0.05, 7.0, 0.7],
		["sine", 62.0, 42.0, 7.5, 1.0],
		["noise_lp", 0.3, 30.0, 0.4],
	]))
	_streams["fence"] = _wav(_mix(0.5, [
		["noise_hp", 0.5, 18.0, 0.35],
		["sine", 910.0, 905.0, 9.0, 0.12],
		["sine", 1730.0, 1720.0, 12.0, 0.09],
	]))
	_streams["bell"] = _wav(_bell(2.4))
	_streams["crowd_roar"] = _wav(_crowd_sound(2.2, true))
	var loop: AudioStreamWAV = _wav(_crowd_sound(6.0, false))
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = loop.data.size() / 2 # 16-bit mono: 2 bytes a sample
	_streams["crowd_loop"] = loop


func _noise() -> float:
	_noise_state = (_noise_state * 1103515245 + 12345) & 0x7fffffff
	return float(_noise_state) / float(0x3fffffff) - 1.0


## Mixes layers into one buffer of `secs`. Layers:
##   ["click", length, amp]                       - a few ms of raw noise (the impact edge)
##   ["noise_lp", coeff, decay, amp]              - low-passed noise (coeff 0..1, lower = duller)
##   ["noise_hp", coeff, decay, amp]              - high-passed noise (bright slap)
##   ["sine", f0, f1, decay, amp]                 - sine gliding f0 -> f1
##   ["swoosh", length, coeff, amp]               - band-limited noise swelling and fading
func _mix(secs: float, layers: Array) -> PackedFloat32Array:
	var n: int = int(secs * RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for layer: Array in layers:
		var lp: float = 0.0
		var lp2: float = 0.0
		var phase: float = 0.0
		for i: int in n:
			var t: float = float(i) / RATE
			var v: float = 0.0
			match String(layer[0]):
				"click":
					v = _noise() * float(layer[2]) if t < float(layer[1]) else 0.0
				"noise_lp":
					# Two one-pole stages: a dull thud needs the steeper roll-off.
					lp += (_noise() - lp) * float(layer[1])
					lp2 += (lp - lp2) * float(layer[1])
					v = lp2 * 3.2 * exp(-t * float(layer[2])) * float(layer[3])
				"noise_hp":
					var x: float = _noise()
					lp += (x - lp) * (1.0 - float(layer[1]))
					v = (x - lp) * exp(-t * float(layer[2])) * float(layer[3])
				"sine":
					var f: float = lerpf(float(layer[1]), float(layer[2]), clampf(t / secs, 0.0, 1.0))
					phase += TAU * f / RATE
					v = sin(phase) * exp(-t * float(layer[3])) * float(layer[4])
				"swoosh":
					lp += (_noise() - lp) * float(layer[2])
					lp2 += (lp - lp2) * 0.08
					var env: float = sin(PI * clampf(t / float(layer[1]), 0.0, 1.0))
					v = (lp - lp2) * 3.0 * env * env * float(layer[3])
			buf[i] += v
	# A 3 ms fade-in / 10 ms fade-out so nothing clicks at the ends.
	for i: int in mini(n, int(0.003 * RATE)):
		buf[i] *= float(i) / (0.003 * RATE)
	var tail: int = int(0.01 * RATE)
	for i: int in mini(n, tail):
		buf[n - 1 - i] *= float(i) / float(tail)
	return buf


## Round bell: a struck metal bell is a few inharmonic partials, the high ones dying first.
func _bell(secs: float) -> PackedFloat32Array:
	var n: int = int(secs * RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var partials: Array = [[620.0, 1.0, 1.3], [1497.0, 0.55, 2.1], [2291.0, 0.32, 3.2], [3150.0, 0.18, 4.5],
		[4370.0, 0.08, 6.0]]
	for i: int in n:
		var t: float = float(i) / RATE
		var v: float = 0.0
		for p: Array in partials:
			v += sin(TAU * float(p[0]) * t) * float(p[1]) * exp(-t * float(p[2]))
		var strike: float = _noise() * 0.4 * exp(-t * 300.0)
		buf[i] = (v * 0.42 + strike) * minf(1.0, t / 0.002)
	return buf


## Crowd: many voices = band-limited noise, slowly swelling and dipping. `roar` makes a one-off
## swell (attack then fade); otherwise a seamless loop of murmur.
func _crowd_sound(secs: float, roar: bool) -> PackedFloat32Array:
	var n: int = int(secs * RATE)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var bands: Array = [[0.10, 0.02, 0.37], [0.18, 0.05, 0.71], [0.28, 0.09, 1.13], [0.4, 0.14, 0.53]]
	for band: Array in bands:
		var lp: float = 0.0
		var lp2: float = 0.0
		var lp3: float = 0.0
		var mod_f: float = float(band[2]) if not roar else float(band[2]) * 2.0
		if not roar:
			mod_f = round(mod_f * secs) / secs # whole cycles: the loop joins without a jump
		for i: int in n:
			var t: float = float(i) / RATE
			lp += (_noise() - lp) * float(band[0])
			lp3 += (lp - lp3) * float(band[0])
			lp2 += (lp3 - lp2) * float(band[1])
			var m: float = 0.65 + 0.35 * sin(TAU * mod_f * t + float(band[0]) * 20.0)
			var env: float = 1.0
			if roar:
				env = minf(1.0, t / 0.18) * exp(-maxf(0.0, t - 0.3) * 1.6)
			buf[i] += (lp3 - lp2) * 3.4 * m * env * 0.5
	if not roar:
		# Cross-fade the last 0.5 s into the start so the noise itself loops seamlessly.
		var x: int = int(0.5 * RATE)
		for i: int in x:
			var w: float = float(i) / float(x)
			buf[i] = buf[i] * w + buf[n - x + i] * (1.0 - w)
		buf = buf.slice(0, n - x)
	return buf


func _wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var peak: float = 0.0001
	for v: float in buf:
		peak = maxf(peak, absf(v))
	var gain: float = minf(1.0, 0.95 / peak)
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i: int in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i] * gain, -1.0, 1.0) * 32767.0))
	var w: AudioStreamWAV = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w
