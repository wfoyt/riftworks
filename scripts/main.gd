extends Node
## Game controller: menu, level flow, player spawning, automation hooks.

var ui: GameUI
var world: Node3D
var builder: LevelBuilder
var env_node: WorldEnvironment
var camera: Camera3D
var player: Player
var portals: PortalManager
var gun: Viewmodel
var rt: Compositor
var rt_fx: RTReflections
var gi_node: VoxelGI
var level_index := -1
var state := "boot"
var _menu_t := 0.0
var _busy := false

func _ready() -> void:
	ui = GameUI.new()
	add_child(ui)
	ui.start_level.connect(func(i: int) -> void: start_level(i))
	ui.resume_requested.connect(_resume)
	ui.restart_requested.connect(func() -> void:
		get_tree().paused = false
		start_level(level_index))
	ui.menu_requested.connect(func() -> void:
		get_tree().paused = false
		show_menu())
	Game.exit_reached.connect(_on_exit)
	Game.player_died.connect(_on_died)
	Game.settings_changed.connect(_apply_settings)
	if Game.is_automation():
		var auto: Node = load("res://scripts/automation.gd").new()
		add_child(auto)
		auto.run(self)
	else:
		show_menu()

# ------------------------------------------------------------------ world

func _clear_world() -> void:
	if world:
		world.queue_free()
		remove_child(world)
	world = null
	builder = null
	player = null
	portals = null
	gun = null
	camera = null
	gi_node = null
	rt_fx = null
	rt = null

func build_world(index: int, with_player: bool) -> void:
	_clear_world()
	level_index = index
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	move_child(world, 0)
	portals = PortalManager.new()
	builder = LevelBuilder.new(world)
	world.add_child(portals)
	portals.builder = builder
	Levels.build(index, builder, portals)
	env_node = WorldEnvironment.new()
	env_node.environment = WorldEnv.make(builder.mood)
	world.add_child(env_node)
	if Game.cmd.has("directonly"):
		env_node.environment.sdfgi_enabled = false
	elif Game.cmd.get("gimode", "voxel") == "voxel" and int(Game.settings.get("gi", 2)) > 0:
		env_node.environment.sdfgi_enabled = false
		gi_node = GIBaker.bake(builder, world, _gi_subdiv())
	portals.setup(builder, env_node.environment)
	camera = Camera3D.new()
	camera.name = "MainCamera"
	camera.fov = float(Game.settings.get("fov", 90.0))
	camera.near = 0.03
	camera.far = 400.0
	camera.cull_mask = 0xFFFFF & ~Game.R_PLAYER_BODY
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	world.add_child(camera)
	camera.make_current()
	_setup_rt()
	portals.portal_placed.connect(_on_portal_placed)
	portals.portal_failed.connect(_on_portal_failed)
	portals.portals_cleared.connect(_on_portals_cleared)
	if with_player:
		player = Player.new()
		world.add_child(player)
		player.setup(portals, camera, builder.player_start, builder.player_yaw)
		gun = Viewmodel.new()
		camera.add_child(gun)
		gun.player = player
		player.gun = gun
		player.fired.connect(_on_fired)
	ui.crosshair.placed = [false, false]

func _setup_rt() -> void:
	rt_fx = null
	if Game.cmd.get("rt", "1") == "0" or not RTReflections.supported():
		return
	var eff := RTReflections.new()
	eff.setup_scene(builder, portals)
	eff.debug = int(Game.cmd.get("rtdebug", "0"))
	eff.flip_y = Game.cmd.get("rtflip", "0") == "1"
	if Game.cmd.has("rtstrength"):
		eff.strength = float(Game.cmd["rtstrength"])
	if Game.cmd.has("rtalpha"):
		eff.debug_alpha = float(Game.cmd["rtalpha"])
	if Game.cmd.has("rtlight"):
		eff.light_scale = float(Game.cmd["rtlight"])
	rt = Compositor.new()
	rt.compositor_effects = [eff.depth_grab, eff]
	camera.compositor = rt
	rt_fx = eff
	_apply_rt()

func _apply_rt() -> void:
	if rt_fx == null or env_node == null:
		return
	var on := bool(Game.settings.get("raytracing", true))
	rt_fx.set_active(on)
	env_node.environment.ssr_enabled = not on

## GI quality setting: HIGH bakes a 128-cell voxel volume, ULTRA a 256-cell one.
func _gi_subdiv() -> VoxelGI.Subdiv:
	return VoxelGI.SUBDIV_256 if int(Game.settings.get("gi", 2)) >= 2 else VoxelGI.SUBDIV_128

func _apply_settings() -> void:
	if camera:
		camera.fov = float(Game.settings.get("fov", 90.0))
	_apply_rt()
	if env_node:
		var gi := int(Game.settings.get("gi", 2))
		var e := env_node.environment
		if Game.cmd.get("gimode", "voxel") == "voxel":
			e.sdfgi_enabled = false
			if gi > 0 and builder and (gi_node == null or gi_node.subdiv != _gi_subdiv()):
				if gi_node:
					gi_node.queue_free()
				gi_node = GIBaker.bake(builder, world, _gi_subdiv())
			if gi_node:
				gi_node.visible = gi > 0
		else:
			e.sdfgi_enabled = gi > 0
			e.sdfgi_cascades = 4 if gi >= 2 else 3
			e.sdfgi_min_cell_size = 0.12 if gi >= 2 else 0.2
		if portals:
			portals.portal_env.sdfgi_enabled = e.sdfgi_enabled
	Sfx.apply_volume()

# ------------------------------------------------------------------ flow

func show_menu() -> void:
	state = "menu"
	get_tree().paused = false
	var showcase := clampi(Game.unlocked - 1, 0, Game.LEVEL_COUNT - 1)
	build_world(showcase, false)
	for d in builder.demo:
		portals.fire(d[2], d[0], (d[1] - d[0]).normalized(), [])
	ui.set_hud_visible(false)
	ui.show_main_menu()
	ui.fade(1.0, 0.0)
	ui.fade(0.0, 1.2)
	Sfx.music(true)

func start_level(i: int) -> void:
	if _busy:
		return
	_busy = true
	get_tree().paused = false
	if state != "boot":
		await ui.fade(1.0, 0.45).finished
	ui.hide_menus()
	build_world(i, true)
	state = "play"
	ui.set_hud_visible(true)
	_capture_mouse()
	player.input_enabled = false
	for k in 8:
		await get_tree().process_frame
	ui.fade(0.0, 1.0)
	ui.show_title(builder.title, builder.subtitle, builder.hint)
	Sfx.play("arrive", -6.0)
	player.input_enabled = true
	_busy = false

func _on_exit() -> void:
	if state != "play" or _busy:
		return
	_busy = true
	state = "transition"
	player.input_enabled = false
	Game.mark_completed(level_index)
	Sfx.play("complete", -2.0)
	ui.flash_message("CHAMBER %02d COMPLETE" % (level_index + 1), 1.4)
	await ui.fade(1.0, 1.6).finished
	_busy = false
	if level_index >= Game.LEVEL_COUNT - 1:
		show_menu()
		state = "ending"
		ui.show_ending()
	else:
		start_level(level_index + 1)

func _on_died() -> void:
	if state != "play" or _busy:
		return
	_busy = true
	state = "transition"
	Sfx.play("death", -2.0)
	ui.post_mat.set_shader_parameter("damage", 0.8)
	await ui.fade(1.0, 0.7, Color(0.08, 0.0, 0.0)).finished
	ui.post_mat.set_shader_parameter("damage", 0.0)
	_busy = false
	start_level(level_index)

## Automated runs (tests, screenshots) never grab the pointer or keyboard.
func _capture_mouse() -> void:
	if not Game.is_automation():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _resume() -> void:
	get_tree().paused = false
	ui.hide_menus()
	_capture_mouse()

func _unhandled_input(event: InputEvent) -> void:
	if Game.is_automation():
		return
	if state == "play":
		if event.is_action_pressed("pause"):
			if get_tree().paused:
				_resume()
			else:
				get_tree().paused = true
				ui.show_pause()
		elif event.is_action_pressed("restart") and not get_tree().paused and not _busy:
			start_level(level_index)
		elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
			_capture_mouse()
	if event.is_action_pressed("screenshot"):
		var p := Game.take_screenshot()
		ui.flash_message("SCREENSHOT SAVED", 0.8)
		print("Screenshot: ", p)

func _process(delta: float) -> void:
	if rt_fx:
		rt_fx.sync()
	if state == "play" and player and not player.dead:
		ui.post_mat.set_shader_parameter("damage", player.damage * 0.75)
	if state == "menu" or state == "ending":
		_menu_t += delta
		if camera and builder:
			var a: Vector3 = builder.menu_cam[0]
			var t: Vector3 = builder.menu_cam[1]
			var sway := Vector3(sin(_menu_t * 0.13) * 0.8, sin(_menu_t * 0.21) * 0.25, cos(_menu_t * 0.11) * 0.5)
			camera.look_at_from_position(a + sway, t + sway * 0.3)

# ------------------------------------------------------------------ effects

func _on_fired(idx: int, res: Dictionary) -> void:
	var col: Color = Game.COLOR_A if idx == 0 else Game.COLOR_B
	var tr: Dictionary = res.get("trace", {})
	if tr.has("segments") and gun:
		FX.tracer(world, tr.segments, col, gun.muzzle_position())
	if not res.get("ok", false):
		ui.crosshair.fail()
		if tr.get("hit", false):
			FX.sparks(world, tr.position, tr.normal, Color(0.7, 0.75, 0.8), 24, 2.0)
		Sfx.play("fizzle", -6.0)

func _on_portal_placed(idx: int) -> void:
	var p := portals.portals[idx]
	ui.crosshair.placed = [portals.portals[0].placed, portals.portals[1].placed]
	ui.crosshair.flash(idx)
	FX.sparks(world, p.global_position, p.normal(), p.color, 50, 3.5)
	Sfx.play3d("portal_open", p.global_position, -2.0)

func _on_portal_failed(_idx: int, _pos: Vector3, _n: Vector3) -> void:
	pass

func _on_portals_cleared() -> void:
	ui.crosshair.placed = [false, false]
	Sfx.play("portals_cleared", -4.0)
