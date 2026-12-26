extends RefCounted

const RATE = 22050

static var cache := {}


static func stream(kind: String) -> AudioStreamWAV:
	if cache.has(kind):
		return cache[kind]
	var wav = to_wav(build(kind))
	cache[kind] = wav
	return wav


static func build(kind: String) -> PackedFloat32Array:
	match kind:
		"pistol":
			return shot(0.42, 0.95, 150.0, 0.018, 0.16, 11)
		"rifle":
			return shot(0.3, 0.85, 120.0, 0.012, 0.11, 23)
		"reload":
			return mix([click(0.0, 0.9, 2400.0), click(0.38, 0.7, 1500.0), click(0.75, 1.0, 3100.0)], 0.95)
		"dry":
			return click(0.0, 0.6, 3600.0, 0.12)
		"switch":
			return mix([click(0.0, 0.5, 1900.0), click(0.12, 0.6, 2800.0)], 0.3)
		"pickup":
			return chime([660.0, 990.0], 0.42, 0.35)
		"key":
			return chime([784.0, 1046.0, 1318.0], 0.8, 0.4)
		"heal":
			return chime([523.0, 659.0, 784.0], 0.6, 0.32)
		"hurt":
			return thud(0.35, 70.0, 0.9)
		"kill":
			return thud(0.45, 55.0, 0.7)
		"groan":
			return growl(1.1, 82.0, 0.45, 5)
		"brute":
			return growl(1.4, 52.0, 0.6, 9)
		"shriek":
			return growl(0.7, 180.0, 0.4, 3)
		"heart":
			return heart()
		"flash":
			return click(0.0, 0.5, 5200.0, 0.06)
		"locked":
			return chime([220.0, 185.0], 0.4, 0.35)
	return PackedFloat32Array([0.0])


static func samples(duration: float) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	out.resize(int(duration * RATE))
	out.fill(0.0)
	return out


static func shot(duration: float, amp: float, thump: float, crack: float, tail: float, seed_value: int) -> PackedFloat32Array:
	var out = samples(duration)
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var low = 0.0
	for i in out.size():
		var t = float(i) / RATE
		var noise = rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.08)
		var v = noise * exp(-t / crack) * 0.9
		v += sin(TAU * thump * t * (1.0 - t * 1.5)) * exp(-t / 0.05) * 0.8
		v += low * exp(-t / tail) * 2.2
		out[i] = clampf(v * amp, -1.0, 1.0)
	return out


static func click(start: float, amp: float, freq: float, duration := 0.08) -> PackedFloat32Array:
	var out = samples(start + duration)
	var rng = RandomNumberGenerator.new()
	rng.seed = int(freq)
	var offset = int(start * RATE)
	for i in range(offset, out.size()):
		var t = float(i - offset) / RATE
		out[i] = (sin(TAU * freq * t) * 0.6 + rng.randf_range(-0.5, 0.5)) * exp(-t / 0.012) * amp
	return out


static func mix(parts: Array, amp: float) -> PackedFloat32Array:
	var length = 0
	for p in parts:
		length = maxi(length, p.size())
	var out = PackedFloat32Array()
	out.resize(length)
	out.fill(0.0)
	for p in parts:
		for i in p.size():
			out[i] += p[i]
	for i in out.size():
		out[i] = clampf(out[i] * amp, -1.0, 1.0)
	return out


static func chime(freqs: Array, duration: float, amp: float) -> PackedFloat32Array:
	var out = samples(duration)
	var step = duration / float(freqs.size() + 1)
	for k in freqs.size():
		var offset = int(step * k * RATE)
		for i in range(offset, out.size()):
			var t = float(i - offset) / RATE
			out[i] += sin(TAU * freqs[k] * t) * exp(-t / 0.18) * amp
	return out


static func thud(duration: float, freq: float, amp: float) -> PackedFloat32Array:
	var out = samples(duration)
	var rng = RandomNumberGenerator.new()
	rng.seed = int(freq * 3.0)
	var low = 0.0
	for i in out.size():
		var t = float(i) / RATE
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.05)
		out[i] = clampf((sin(TAU * freq * t * (1.0 - t)) * 0.9 + low * 1.5) * exp(-t / 0.09) * amp, -1.0, 1.0)
	return out


static func growl(duration: float, freq: float, amp: float, seed_value: int) -> PackedFloat32Array:
	var out = samples(duration)
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	var phase = 0.0
	var low = 0.0
	for i in out.size():
		var t = float(i) / RATE
		var env = sin(PI * clampf(t / duration, 0.0, 1.0))
		var f = freq * (1.0 + 0.18 * sin(TAU * 5.5 * t) + 0.25 * sin(TAU * 0.9 * t))
		phase += f / RATE
		var saw = fmod(phase, 1.0) * 2.0 - 1.0
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.15)
		out[i] = clampf((saw * 0.55 + low * 0.6) * env * amp, -1.0, 1.0)
	return out


static func heart() -> PackedFloat32Array:
	var out = samples(0.9)
	for beat in [0.0, 0.22]:
		var offset = int(beat * RATE)
		for i in range(offset, out.size()):
			var t = float(i - offset) / RATE
			out[i] += sin(TAU * 48.0 * t) * exp(-t / 0.05) * 0.8
	return out


static func to_wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var bytes = PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 30000.0))
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
