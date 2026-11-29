extends Node
## Patch Day sound effects, synthesised once at startup from a few square, triangle and noise
## segments into 16-bit AudioStreamWAVs. There are no audio files, so nothing to license or download.
##
##   Sfx.play("pickup")   from anywhere; a no-op until main.gd adds the Sfx node, so unit tests and
##                        headless bots stay silent.
##   M                    toggles mute.

const Web := preload("res://demo/patch_day/web.gd")
const RATE := 22050
const VOICES := 8
## name -> segments. Each segment: wave ("square" | "tri" | "noise"), start and end frequency (Hz),
## duration (s), volume (0..1). Segments play back to back.
const SOUNDS := {
	"dash": [["noise", 2400.0, 600.0, 0.11, 0.32]],
	"pickup": [["square", 660.0, 660.0, 0.05, 0.22], ["square", 880.0, 880.0, 0.05, 0.22], ["square", 1320.0, 1320.0, 0.09, 0.2]],
	"portal": [["tri", 220.0, 880.0, 0.32, 0.4], ["tri", 880.0, 1100.0, 0.12, 0.25]],
	"hurt": [["square", 260.0, 110.0, 0.11, 0.3], ["noise", 900.0, 300.0, 0.07, 0.25]],
	"death": [["square", 440.0, 70.0, 0.55, 0.28]],
	"exit": [["tri", 330.0, 990.0, 0.28, 0.4], ["square", 1320.0, 1320.0, 0.06, 0.12]],
	"windup": [["square", 120.0, 240.0, 0.32, 0.14]],
	"slam": [["noise", 500.0, 120.0, 0.2, 0.45]],
	"shoot": [["square", 950.0, 380.0, 0.08, 0.16]],
	"heal": [["square", 523.0, 523.0, 0.06, 0.2], ["square", 784.0, 784.0, 0.1, 0.2]],
	"patch": [["tri", 1046.0, 1046.0, 0.08, 0.22], ["tri", 1568.0, 1568.0, 0.14, 0.18]],
	"ui": [["square", 880.0, 880.0, 0.035, 0.14]],
	"hover": [["tri", 1200.0, 1200.0, 0.025, 0.1]],
	"room": [["tri", 392.0, 392.0, 0.09, 0.3], ["tri", 523.0, 523.0, 0.09, 0.3], ["tri", 784.0, 784.0, 0.16, 0.28]],
	"star": [["square", 988.0, 988.0, 0.06, 0.18], ["tri", 1976.0, 1976.0, 0.16, 0.22]],
	"star_miss": [["tri", 330.0, 262.0, 0.12, 0.16]],
	"talk": [["square", 520.0, 560.0, 0.03, 0.08]],
	"whoosh": [["noise", 1800.0, 400.0, 0.16, 0.18]],
	"boost": [["noise", 500.0, 2600.0, 0.12, 0.2], ["tri", 520.0, 1040.0, 0.08, 0.14]],
	"lever": [["square", 190.0, 120.0, 0.05, 0.28], ["noise", 900.0, 200.0, 0.14, 0.3]],
	"checkpoint": [["tri", 660.0, 660.0, 0.07, 0.24], ["tri", 990.0, 990.0, 0.07, 0.24], ["tri", 1320.0, 1320.0, 0.14, 0.2]],
	"fanfare": [["square", 523.0, 523.0, 0.1, 0.2], ["square", 659.0, 659.0, 0.1, 0.2], ["square", 784.0, 784.0, 0.1, 0.2], ["tri", 1046.0, 1046.0, 0.35, 0.26]],
}

## Short buzzes on phones that support it (web.gd), tied to these sounds.
const HAPTICS := {"hurt": 40, "death": 140, "pickup": 15, "portal": 25}

static var _instance: Node = null
static var _muted := false

var muted: bool:
	get:
		return _muted
	set(v):
		_muted = v


static func is_muted() -> bool:
	return _muted


static func set_muted(on: bool) -> void:
	_muted = on
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


static func play(sound: String, pitch := 1.0) -> void:
	if _instance != null and is_instance_valid(_instance):
		_instance.call("_play", sound, pitch)


func _enter_tree() -> void:
	_instance = self


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


func _ready() -> void:
	name = "Sfx"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for sound: String in SOUNDS:
		_streams[sound] = synthesize(SOUNDS[sound])
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		add_child(p)
		_players.append(p)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		muted = not muted


func _play(sound: String, pitch: float) -> void:
	if HAPTICS.has(sound):
		Web.vibrate(int(HAPTICS[sound]))
	if muted or not _streams.has(sound):
		return
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = _streams[sound]
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	p.play()


## Pure: renders `segments` to a mono 16-bit AudioStreamWAV at RATE. A 4 ms attack and an
## exponential decay per segment avoid clicks.
static func synthesize(segments: Array) -> AudioStreamWAV:
	var total := 0
	for s: Array in segments:
		total += int(float(s[3]) * RATE)
	var data := PackedByteArray()
	data.resize(total * 2)
	var i := 0
	var phase := 0.0
	var noise := 0.0
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for s: Array in segments:
		var wave: String = s[0]
		var f0 := float(s[1])
		var f1 := float(s[2])
		var n := int(float(s[3]) * RATE)
		var vol := float(s[4])
		var attack := int(0.004 * RATE)
		for k in n:
			var t := float(k) / float(maxi(1, n - 1))
			var f := lerpf(f0, f1, t)
			phase = fmod(phase + f / RATE, 1.0)
			var v := 0.0
			match wave:
				"square":
					v = 1.0 if phase < 0.5 else -1.0
				"tri":
					v = 4.0 * absf(phase - 0.5) - 1.0
				_:
					# Noise, sample-and-hold at f, then a one-pole low-pass that also follows f.
					if phase < f / RATE:
						noise = rng.randf_range(-1.0, 1.0)
					var a := clampf(f / RATE * 6.0, 0.02, 1.0)
					lp += (noise - lp) * a
					v = lp
			var env := minf(1.0, float(k) / maxf(1.0, attack)) * exp(-3.2 * t)
			data.encode_s16(i * 2, int(clampf(v * vol * env, -1.0, 1.0) * 32767.0))
			i += 1
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
