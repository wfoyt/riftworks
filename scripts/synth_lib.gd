class_name SynthLib
extends RefCounted
## Tiny offline synthesizer for all game sounds.

const SR := 44100

static func _wav(samples: PackedFloat32Array, rate := SR, loop := false) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	var peak := 0.0001
	for s in samples:
		peak = maxf(peak, absf(s))
	var g := 0.92 / peak if peak > 0.92 else 1.0
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i] * g, -1.0, 1.0) * 32000.0))
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w

static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * SR))
	return b

static func make(n: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(n)
	match n:
		"fire_a":
			return _zap(rng, 1500.0, 320.0, 0.22, 0.0)
		"fire_b":
			return _zap(rng, 1150.0, 230.0, 0.24, 0.3)
		"portal_open":
			return _whoosh(rng, 0.55, 300.0, 2400.0, 0.9, true)
		"teleport":
			return _whoosh(rng, 0.4, 1800.0, 400.0, 0.7, false)
		"fizzle":
			return _crackle(rng, 0.35)
		"portals_cleared":
			return _sweep_down(rng, 0.7)
		"pickup":
			return _blip(520.0, 880.0, 0.16, 0.5)
		"drop":
			return _blip(700.0, 380.0, 0.14, 0.4)
		"deny":
			return _beeps([220.0, 180.0], 0.07, 0.05)
		"jump":
			return _thud(rng, 140.0, 0.12, 0.25)
		"land":
			return _thud(rng, 90.0, 0.22, 0.6)
		"step":
			return _step(rng)
		"door":
			return _servo(rng, 1.1)
		"button_on":
			return _chime([660.0, 990.0], 0.5, true)
		"button_off":
			return _chime([660.0, 440.0], 0.45, true)
		"impact":
			return _thud(rng, 70.0, 0.25, 0.8)
		"dissolve":
			return _shimmer(rng, 1.2, true)
		"spawn":
			return _chime([880.0, 1320.0, 1760.0], 0.8, false)
		"complete":
			return _arp([523.25, 659.25, 783.99, 987.77, 1174.66], 0.11, 2.2)
		"arrive":
			return _swell(rng, 2.2)
		"death":
			return _boom(rng, 1.4)
		"ui_click":
			return _blip(1200.0, 1500.0, 0.05, 0.3)
		"ui_hover":
			return _blip(2000.0, 2100.0, 0.025, 0.15)
		"laser_hit":
			return _chime([440.0, 660.0, 880.0], 0.6, true)
	return null

static func _env(t: float, a: float, d: float) -> float:
	if t < a:
		return t / a
	return exp(-(t - a) / d)

static func _zap(rng: RandomNumberGenerator, f0: float, f1: float, dur: float, fm: float) -> AudioStreamWAV:
	var b := _buf(dur + 0.15)
	var ph := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / SR
		var k := clampf(t / dur, 0.0, 1.0)
		var f := lerpf(f0, f1, 1.0 - pow(1.0 - k, 3.0))
		ph += TAU * f / SR
		ph2 += TAU * f * 2.01 / SR
		var tone := sin(ph + sin(ph2) * (0.8 + fm))
		var nz := rng.randf_range(-1.0, 1.0)
		lp += 0.25 * (nz - lp)
		var e := _env(t, 0.004, dur * 0.35)
		var sub := sin(TAU * 70.0 * t) * exp(-t * 30.0)
		b[i] = (tone * 0.55 + lp * 0.35 * exp(-t * 25.0) + sub * 0.5) * e
	return _wav(b)

static func _whoosh(rng: RandomNumberGenerator, dur: float, fa: float, fb: float, q: float, hum: bool) -> AudioStreamWAV:
	var b := _buf(dur + 0.2)
	var low := 0.0
	var band := 0.0
	for i in b.size():
		var t := float(i) / SR
		var k := clampf(t / dur, 0.0, 1.0)
		var fc := lerpf(fa, fb, k * k * (3.0 - 2.0 * k))
		var f := 2.0 * sin(PI * fc / SR)
		var x := rng.randf_range(-1.0, 1.0)
		low += f * band
		var high := x - low - q * band
		band += f * high
		var e := sin(PI * clampf(t / (dur + 0.1), 0.0, 1.0))
		var s := band * 0.6 * e
		if hum:
			s += sin(TAU * 110.0 * t + sin(TAU * 3.0 * t)) * 0.25 * e + sin(TAU * 220.5 * t) * 0.1 * e
		b[i] = s
	return _wav(b)

static func _crackle(rng: RandomNumberGenerator, dur: float) -> AudioStreamWAV:
	var b := _buf(dur)
	var hp := 0.0
	for i in b.size():
		var t := float(i) / SR
		var x := rng.randf_range(-1.0, 1.0) if rng.randf() < 0.08 + 0.3 * exp(-t * 10.0) else 0.0
		hp = x - hp * 0.3
		b[i] = (hp * 0.7 + sin(TAU * 180.0 * t) * 0.15) * exp(-t * 6.0)
	return _wav(b)

static func _sweep_down(rng: RandomNumberGenerator, dur: float) -> AudioStreamWAV:
	var b := _buf(dur)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / SR
		var f := lerpf(1800.0, 150.0, pow(t / dur, 0.6))
		ph += TAU * f / SR
		b[i] = (sin(ph) * 0.4 + sin(ph * 1.5) * 0.2 + rng.randf_range(-0.1, 0.1)) * exp(-t * 3.5)
	return _wav(b)

static func _blip(f0: float, f1: float, dur: float, amp: float) -> AudioStreamWAV:
	var b := _buf(dur + 0.05)
	var ph := 0.0
	for i in b.size():
		var t := float(i) / SR
		var f := lerpf(f0, f1, clampf(t / dur, 0.0, 1.0))
		ph += TAU * f / SR
		b[i] = (sin(ph) + 0.3 * sin(ph * 2.0)) * amp * _env(t, 0.003, dur * 0.4)
	return _wav(b)

static func _beeps(freqs: Array, dur: float, gap: float) -> AudioStreamWAV:
	var b := _buf((dur + gap) * freqs.size() + 0.05)
	for k in freqs.size():
		var start := int((dur + gap) * k * SR)
		for i in int(dur * SR):
			var t := float(i) / SR
			b[start + i] += sin(TAU * freqs[k] * t) * 0.5 * _env(t, 0.005, dur * 0.5)
	return _wav(b)

static func _thud(rng: RandomNumberGenerator, f: float, dur: float, nz: float) -> AudioStreamWAV:
	var b := _buf(dur + 0.05)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / SR
		lp += 0.08 * (rng.randf_range(-1.0, 1.0) - lp)
		var ff := f * (1.0 + 1.5 * exp(-t * 40.0))
		b[i] = (sin(TAU * ff * t) * 0.8 + lp * nz * 2.0) * exp(-t / (dur * 0.3))
	return _wav(b)

static func _step(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var b := _buf(0.12)
	var band := 0.0
	var low := 0.0
	var f := 2.0 * sin(PI * 900.0 / SR)
	for i in b.size():
		var t := float(i) / SR
		var x := rng.randf_range(-1.0, 1.0)
		low += f * band
		var high := x - low - 1.2 * band
		band += f * high
		b[i] = (band * 0.6 + sin(TAU * 110.0 * t) * 0.3) * exp(-t * 45.0)
	return _wav(b)

static func _servo(rng: RandomNumberGenerator, dur: float) -> AudioStreamWAV:
	var b := _buf(dur + 0.3)
	var ph := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / SR
		var k := clampf(t / dur, 0.0, 1.0)
		var f := 70.0 + 50.0 * sin(PI * k)
		ph += TAU * f / SR
		var saw := fmod(ph / TAU, 1.0) * 2.0 - 1.0
		lp += 0.06 * (saw - lp)
		var e := smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(dur - 0.15, dur, t))
		var clunk := 0.0
		if t > dur - 0.02:
			var tc := t - (dur - 0.02)
			clunk = (sin(TAU * 60.0 * tc) + rng.randf_range(-0.5, 0.5)) * exp(-tc * 25.0)
		b[i] = lp * 0.7 * e + rng.randf_range(-0.03, 0.03) * e + clunk * 0.9
	return _wav(b)

static func _chime(freqs: Array, dur: float, click: bool) -> AudioStreamWAV:
	var b := _buf(dur + 0.1)
	for k in freqs.size():
		var start := int(k * 0.07 * SR)
		for i in range(start, b.size()):
			var t := float(i - start) / SR
			var f: float = freqs[k]
			b[i] += (sin(TAU * f * t) + 0.25 * sin(TAU * f * 2.76 * t) * exp(-t * 8.0)) * 0.35 * exp(-t * 4.0)
	if click:
		for i in int(0.01 * SR):
			b[i] += sin(TAU * 2500.0 * i / SR) * 0.4 * (1.0 - float(i) / (0.01 * SR))
	return _wav(b)

static func _shimmer(rng: RandomNumberGenerator, dur: float, up: bool) -> AudioStreamWAV:
	var b := _buf(dur)
	var phs := [0.0, 0.0, 0.0, 0.0]
	for i in b.size():
		var t := float(i) / SR
		var k := t / dur
		var s := 0.0
		for j in 4:
			var f := (400.0 + 300.0 * j) * (1.0 + (k if up else 1.0 - k) * 1.5)
			phs[j] += TAU * f / SR
			s += sin(phs[j]) * 0.18
		b[i] = (s + rng.randf_range(-0.15, 0.15) * k) * sin(PI * k)
	return _wav(b)

static func _arp(freqs: Array, step: float, dur: float) -> AudioStreamWAV:
	var b := _buf(dur)
	for k in freqs.size():
		var start := int(k * step * SR)
		for i in range(start, b.size()):
			var t := float(i - start) / SR
			var f: float = freqs[k]
			b[i] += (sin(TAU * f * t) * 0.5 + sin(TAU * f * 2.0 * t) * 0.15 + sin(TAU * f * 3.01 * t) * 0.06) * exp(-t * 2.2) * 0.35
	return _wav(b)

static func _swell(rng: RandomNumberGenerator, dur: float) -> AudioStreamWAV:
	var b := _buf(dur)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / SR
		var k := t / dur
		lp += 0.02 * (rng.randf_range(-1.0, 1.0) - lp)
		var e := sin(PI * k)
		b[i] = (sin(TAU * 55.0 * t) * 0.4 + sin(TAU * 110.0 * t) * 0.2 + sin(TAU * 164.8 * t) * 0.12 + lp * 0.8) * e * e
	return _wav(b)

static func _boom(rng: RandomNumberGenerator, dur: float) -> AudioStreamWAV:
	var b := _buf(dur)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / SR
		lp += 0.03 * (rng.randf_range(-1.0, 1.0) - lp)
		var f := 45.0 + 60.0 * exp(-t * 6.0)
		b[i] = (sin(TAU * f * t) * 0.9 + lp * 2.5) * exp(-t * 2.5)
	return _wav(b)

## Ambient score: slow evolving pad over four chords, rendered to a seamless loop.
static func make_music() -> AudioStreamWAV:
	var rate := 22050
	var chord_len := 9.0
	var chords := [
		[45, 57, 64, 67, 71, 74],
		[41, 53, 60, 64, 69, 72],
		[48, 55, 62, 64, 67, 71],
		[43, 55, 59, 62, 66, 69],
	]
	var total := int(chord_len * chords.size() * rate)
	var out := PackedFloat32Array()
	out.resize(total)
	var table_size := 2048
	var table := PackedFloat32Array()
	table.resize(table_size)
	for i in table_size:
		var p := TAU * i / table_size
		table[i] = sin(p) * 0.7 + sin(p * 2.0) * 0.18 + sin(p * 3.0) * 0.08 + sin(p * 4.0) * 0.04
	var seg := int(chord_len * rate)
	var fade := int(2.5 * rate)
	for c in chords.size():
		var notes: Array = chords[c]
		var start := c * seg
		for ni in notes.size():
			var f := 440.0 * pow(2.0, (notes[ni] - 69) / 12.0)
			var amp := 0.16 if ni == 0 else 0.1
			for det: float in [-0.12, 0.12]:
				var inc := f * pow(2.0, det / 12.0) / rate * table_size
				var ph := float(ni * 97 % table_size)
				for i in range(-fade, seg + fade):
					var idx := (start + i + total) % total
					var e := 1.0
					if i < fade:
						e = clampf(float(i + fade) / float(2 * fade), 0.0, 1.0)
					elif i > seg - fade:
						e = clampf(float(seg + fade - i) / float(2 * fade), 0.0, 1.0)
					e = e * e * (3.0 - 2.0 * e)
					var trem := 0.85 + 0.15 * sin(TAU * (0.07 + 0.013 * ni) * float(i) / rate + ni)
					out[idx] += table[int(ph) % table_size] * amp * e * trem
					ph += inc
					if ph >= table_size:
						ph -= table_size
	# circular feedback delay for space
	var d := int(0.42 * rate)
	for pass_i in 2:
		for i in total:
			out[i] += out[(i - d + total) % total] * 0.28
	# soft lowpass
	var lp := 0.0
	for pass_i in 2:
		for i in total:
			lp += 0.35 * (out[i] - lp)
			out[i] = lp
	return _wav(out, rate, true)
