extends SceneTree
## ДЕКОДЕР ЗВУКА В WAV (инструмент, ТЗ 13.11.2026): проигрывает поток через
## AudioEffectCapture (dummy-драйвер в headless микширует — приём Slice.gd) и
## пишет моно 16 бит целиком, для разбора внешними скриптами.
## Запуск: godot --headless --path . -s res://qa_audio_env/Decode.gd -- src=res://... out=<абс. путь .wav>

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var src := ""
	var out := ""
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("src="):
			src = s.substr(4)
		elif s.begins_with("out="):
			out = s.substr(4)
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, "Decode")
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 16.0
	AudioServer.add_bus_effect(idx, cap)
	var mix: int = int(AudioServer.get_mix_rate())
	var st: AudioStream = null
	if ResourceLoader.exists(src):
		st = load(src)
	elif src.get_extension().to_lower() == "mp3":
		st = AudioStreamMP3.load_from_file(src)   # файл ещё не импортирован
	if st == null:
		print("НЕТ ФАЙЛА " + src)
		quit()
		return
	var length: float = st.get_length()
	print("файл %s: %.2f с, mix %d Гц" % [src.get_file(), length, mix])
	var p := AudioStreamPlayer.new()
	p.bus = "Decode"
	p.stream = st
	root.add_child(p)
	cap.clear_buffer()
	p.play(0.0)
	var pcm := PackedFloat32Array()
	var t0 := Time.get_ticks_msec()
	var budget: int = int((length + 0.5) * 1000.0)
	while Time.get_ticks_msec() - t0 < budget:
		await process_frame
		var avail := cap.get_frames_available()
		if avail > 0:
			var buf := cap.get_buffer(avail)
			var base: int = pcm.size()
			pcm.resize(base + buf.size())
			for i in range(buf.size()):
				pcm[base + i] = (buf[i].x + buf[i].y) * 0.5
	p.stop()
	var n: int = pcm.size()
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		data.encode_s16(i * 2, int(clampf(pcm[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix
	wav.stereo = false
	wav.data = data
	print("захвачено %.2f с → %s, код %d" % [float(n) / float(mix), out, wav.save_to_wav(out)])
	quit()
