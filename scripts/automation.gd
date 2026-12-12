extends Node
## Command-line automation: screenshots, tours and functional tests.
## godot --path . -- --shot=1 --level=3 [--cam=x,y,z,tx,ty,tz] [--demo] --out=file.png
## godot --path . -- --test=<name>

var main: Node
var out_dir := ""

func run(m: Node) -> void:
	main = m
	out_dir = Game.cmd.get("outdir", OS.get_user_data_dir())
	await get_tree().process_frame
	if Game.cmd.has("test"):
		var t: Node = load("res://scripts/tests.gd").new()
		add_child(t)
		var ok: bool = await t.run(main, String(Game.cmd["test"]))
		print("TESTS ", "PASSED" if ok else "FAILED")
		get_tree().quit(0 if ok else 1)
	elif Game.cmd.has("tour"):
		await _tour()
		get_tree().quit()
	else:
		await _shot()
		get_tree().quit()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _shot() -> void:
	if Game.cmd.get("shot") in ["mainmenu", "ending"]:
		Game.unlocked = int(Game.cmd.get("unlocked", "1"))
		main.show_menu()
		if Game.cmd.get("shot") == "ending":
			main.state = "ending"
			main.ui.show_ending()
		await _frames(int(Game.cmd.get("frames", "150")))
		_save(Game.cmd.get("out", out_dir + "/shot.png"))
		get_tree().quit()
		return
	var lvl := int(Game.cmd.get("level", "1")) - 1
	main.build_world(lvl, true)
	main.state = "play"
	main.ui.set_hud_visible(true)
	main.ui.fade(0.0, 0.0)
	var b: LevelBuilder = main.builder
	if Game.cmd.has("title"):
		main.ui.show_title(b.title, b.subtitle, b.hint)
	if Game.cmd.has("demo"):
		for d in b.demo:
			main.portals.fire(d[2], d[0], (d[1] - d[0]).normalized(), [main.player.get_rid()])
	if Game.cmd.has("cam"):
		var v := (Game.cmd["cam"] as String).split_floats(",")
		_pose_player(Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]))
	elif Game.cmd.get("shot") == "menu":
		_pose_player(b.menu_cam[0], b.menu_cam[1])
	if Game.cmd.has("debug"):
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
		for p: Portal in main.portals.portals:
			for vp in p.viewports:
				RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var turn := deg_to_rad(float(Game.cmd.get("turn", "0")))   # deg/s, motion artefact checks
	for i in int(Game.cmd.get("frames", "90")):
		if turn != 0.0:
			main.player.yaw += turn * get_process_delta_time()
		await get_tree().process_frame
	if Game.cmd.has("debug"):
		print("DBG main gpu ms ", RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
		for p: Portal in main.portals.portals:
			for vp in p.viewports:
				print("DBG  vp gpu ms ", RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
		var cam := get_viewport().get_camera_3d()
		print("DBG cam ", cam.name, " ", cam.global_position)
		for p: Portal in main.portals.portals:
			print("DBG portal placed=", p.placed, " linked=", p.linked, " levels=", p.rendered_levels, " pos=", p.global_position, " n=", p.normal(), " cam0=", p.mat.get_shader_parameter("cam0"), " vis=", p.visible_from(cam.global_transform, cam.fov, 16.0/9.0, cam.near))
			for k in p.rendered_levels:
				print("DBG   view", k, " cam=", p.cameras[k].global_transform.origin, " fwd=", -p.cameras[k].global_transform.basis.z)
				p.viewports[k].get_texture().get_image().save_png(String(Game.cmd.get("out")).get_basename() + "_v%d_%d.png" % [p.index, k])
	_save(Game.cmd.get("out", out_dir + "/shot.png"))

## Put the player so the eye sits at `eye` looking at `target`.
func _pose_player(eye: Vector3, target: Vector3) -> void:
	var p: Player = main.player
	var d := (target - eye).normalized()
	p.global_position = eye - Vector3.UP * Player.EYE
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	if Game.cmd.has("freeze"):
		p.process_mode = Node.PROCESS_MODE_DISABLED
		p.camera.global_transform = Transform3D(p.look_basis(), eye)

func _save(path: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT saved ", path, " fps=", Engine.get_frames_per_second())

func _tour() -> void:
	var from := int(Game.cmd.get("from", "1")) - 1
	var to := int(Game.cmd.get("to", "10")) - 1
	for i in range(from, to + 1):
		main.build_world(i, true)
		main.state = "play"
		main.ui.fade(0.0, 0.0)
		var b: LevelBuilder = main.builder
		for d in b.demo:
			main.portals.fire(d[2], d[0], (d[1] - d[0]).normalized(), [main.player.get_rid()])
		_pose_player(b.menu_cam[0], b.menu_cam[1])
		main.player.process_mode = Node.PROCESS_MODE_DISABLED
		main.camera.look_at_from_position(b.menu_cam[0], b.menu_cam[1])
		await _frames(int(Game.cmd.get("frames", "100")))
		_save("%s/tour_%02d_a.png" % [out_dir, i + 1])
		main.player.process_mode = Node.PROCESS_MODE_INHERIT
		_pose_player(b.player_start + Vector3.UP * 1.6, b.player_start + Vector3.UP * 1.6 + Basis(Vector3.UP, b.player_yaw) * Vector3(0, -0.1, -5))
		await _frames(60)
		_save("%s/tour_%02d_b.png" % [out_dir, i + 1])
