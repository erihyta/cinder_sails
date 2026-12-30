extends Node3D
## Sweeps the FFT ocean's settings and prints average / p95 frame time for each.
## Args after "--": out=<png folder> secs=<seconds per config>
const WARMUP := 0.8
var secs := 1.8
var out := ""
var only := PackedInt32Array() ## config indices to run; empty = all

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
		if a.begins_with("only="):
			for i in a.substr(5).split(","): only.append(i.to_int())
		if a.begins_with("secs="): secs = a.substr(5).to_float()
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("GPU: ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_current_rendering_method(), " | ", get_viewport().get_visible_rect().size)
	var water = $Water
	var spray = $Water/WaterSprayEmitter
	var env: Environment = $Environment.environment
	# name, map size, mesh(0 low,1 high), updates/s, spray, volumetric fog
	var configs := [
		["water hidden (baseline)", 0, 0, 0, false, false],
		["1024 high 50Hz spray+fog (as shipped)", 1024, 1, 50, true, true],
		["1024 high 50Hz", 1024, 1, 50, false, false],
		["512  high 50Hz", 512, 1, 50, false, false],
		["256  high 50Hz", 256, 1, 50, false, false],
		["256  low  30Hz", 256, 0, 30, false, false],
		["128  low  30Hz", 128, 0, 30, false, false],
		["128  low  FFT frozen", 128, 0, -1, false, false],
		["1024 high FFT frozen", 1024, 1, -1, false, false],
		["256  high 30Hz", 256, 1, 30, false, false],
	]
	for c in configs:
		if not only.is_empty() and not only.has(configs.find(c)): continue
		water.visible = c[1] > 0
		spray.visible = c[4]
		env.volumetric_fog_enabled = c[5]
		if c[1] > 0:
			if water.map_size != c[1]: water.map_size = c[1]
			water.mesh_quality = c[2]
			if c[3] >= 0: water.updates_per_second = c[3]
		water.set_process(c[1] > 0 and c[3] >= 0)
		await measure(c[0])
		if out != "" and c[1] > 0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out.path_join("fft_%d_%d.png" % [c[1], c[2]]))
	get_tree().quit()

func measure(label: String) -> void:
	await get_tree().create_timer(WARMUP).timeout
	var t: Array[float] = []
	var start := Time.get_ticks_usec()
	var last := start
	while Time.get_ticks_usec() - start < secs * 1e6:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		t.append((now - last) / 1000.0)
		last = now
	var avg: float = t.reduce(func(a, b): return a + b, 0.0) / t.size()
	t.sort()
	print("%-40s avg %6.2f ms (%5.0f fps)  p95 %6.2f ms" % [label, avg, 1000.0 / avg, t[int(t.size() * 0.95)]])
