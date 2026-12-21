# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends AudioStreamPlayer
## One short plucked bell transposed for footsteps and pickups.

static var bell: AudioStreamWAV


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not bell:
		var rate := 22050
		var bytes := PackedByteArray()
		bytes.resize(2 * int(rate * 0.42))
		for i in bytes.size() >> 1:
			var t := float(i) / rate
			var phase := TAU * 523.25 * t
			var attack := minf(t / 0.009, 1)
			var tone := sin(phase) + sin(phase * 2.01) * 0.27 + sin(phase * 3.02) * 0.08
			bytes.encode_s16(i * 2, int(22000 * tone * attack * exp(-13 * t)))
		bell = AudioStreamWAV.new()
		bell.mix_rate = rate
		bell.format = AudioStreamWAV.FORMAT_16_BITS
		bell.data = bytes
	stream = bell
	max_polyphony = 4


func _exit_tree() -> void:
	stop()


func ping() -> void:
	_note(0.75, -27)


func pickup(count: int, total: int) -> void:
	if not stream:
		return
	_note([1.0, 1.25, 1.5][(count - 1) % 3], -17)
	if count == total:
		var phrase := create_tween()
		for pitch in [1.25, 1.5, 2.0]:
			phrase.tween_interval(0.105)
			phrase.tween_callback(_note.bind(pitch, -19.0))


func _note(pitch: float, gain: float) -> void:
	if not stream:
		return
	pitch_scale = pitch
	volume_db = gain
	play()
