extends Node
## Functional tests, run with:  godot --path . -- --test=all  (or --test=walk etc.)
## Every test builds a fresh world, drives the player through bot input and checks
## the outcome. Level solutions (builder.solution) are replayed to prove every
## chamber can be completed.

const TEST_LEVEL := 99

var main: Node
var fails: Array = []
var _exit_hits := 0
var _deaths := 0

func run(m: Node, which: String) -> bool:
	main = m
	Game.exit_reached.connect(func() -> void: _exit_hits += 1)
	Game.player_died.connect(func() -> void: _deaths += 1)
	# keep the game's own handlers from reloading/advancing levels under the tests
	if Game.exit_reached.is_connected(main._on_exit):
		Game.exit_reached.disconnect(main._on_exit)
	if Game.player_died.is_connected(main._on_died):
		Game.player_died.disconnect(main._on_died)
	var all := ["placement", "walk", "walk_back", "fling", "cube_carry", "cube_drop", "recursion", "exit", "death", "levels"]
	for i in 10:
		all.append("solve%d" % (i + 1))
	all.append("flow")
	var names: Array = all if which == "all" else Array(which.split(","))
	for n: String in names:
		var before := fails.size()
		var t0 := Time.get_ticks_msec()
		match n:
			"placement": await t_placement()
			"walk": await t_walk()
			"walk_back": await t_walk_back()
			"fling": await t_fling()
			"cube_carry": await t_cube_carry()
			"cube_drop": await t_cube_drop()
			"recursion": await t_recursion()
			"exit": await t_exit()
			"death": await t_death()
			"levels": await t_levels()
			"flow": await t_flow()
			_:
				if n.begins_with("solve"):
					await t_solve(int(n.substr(5)) - 1)
				else:
					_fail("unknown test " + n)
		var ok := fails.size() == before
		print("TEST %-12s %s  (%d ms)" % [n, "ok" if ok else "FAIL", Time.get_ticks_msec() - t0])
	for f in fails:
		print("  FAIL: ", f)
	return fails.is_empty()

# ----------------------------------------------------------------- helpers

func _fail(msg: String) -> void:
	fails.append(msg)
	push_warning("TEST FAIL: " + msg)

func check(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
	return cond

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func seconds(s: float) -> void:
	await frames(int(s * Engine.physics_ticks_per_second))

func build(idx: int) -> void:
	main.build_world(idx, true)
	main.state = "play"
	main.ui.fade(0.0, 0.0)
	_exit_hits = 0
	_deaths = 0
	await frames(6)

func pose(eye: Vector3, target: Vector3) -> void:
	var p: Player = main.player
	var d := (target - eye).normalized()
	p.global_position = eye - Vector3.UP * Player.EYE
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))
	p.velocity = Vector3.ZERO
	p.dead = false
	p.reset_physics_interpolation()

func fire_at(idx: int, eye: Vector3, target: Vector3) -> bool:
	var res: Dictionary = main.portals.fire(idx, eye, (target - eye).normalized(), [main.player.get_rid()])
	await frames(2)
	return bool(res.get("ok", false)) and main.portals.portals[idx].placed

func walk(dir: Vector2, s: float, until: Callable = Callable()) -> bool:
	var p: Player = main.player
	p.bot_move = dir
	var n := int(s * Engine.physics_ticks_per_second)
	for i in n:
		await get_tree().physics_frame
		if until.is_valid() and until.call():
			p.bot_move = Vector2.ZERO
			return true
	p.bot_move = Vector2.ZERO
	return false

func forward() -> Vector3:
	return -main.player.look_basis().z

# ------------------------------------------------------------------- tests

func t_placement() -> void:
	await build(TEST_LEVEL)
	var pm: PortalManager = main.portals
	check(await fire_at(0, Vector3(0, 1.6, 0), Vector3(10, 2.0, 0)), "rift on east ceramic panel")
	var r: Portal = pm.portals[0]
	check(absf(r.global_position.x - 10.0) < 0.05 and r.normal().dot(Vector3.LEFT) > 0.99, "east rift sits on the wall facing -x")
	check(r.global_position.y - Portal.VH >= -0.01, "east rift does not dip below the floor")
	# metal is not rift-capable
	pm.clear_portals()
	await frames(2)
	await fire_at(1, Vector3(0, 1.6, 0), Vector3(0, 2.0, 10))
	check(not pm.portals[1].placed, "rift must not bond to metal (south wall)")
	# shot near the panel edge gets nudged inside the panel
	check(await fire_at(1, Vector3(0, 1.6, 0), Vector3(3.9, 4.9, -10)), "edge shot nudged onto north panel")
	var q: Portal = pm.portals[1]
	check(q.global_position.x + Portal.VW <= 4.01 and q.global_position.y + Portal.VH <= 5.01, "nudged rift stays inside panel")
	# floor rift
	check(await fire_at(0, Vector3(-3, 3, -4), Vector3(-3, 0, -7)), "floor rift on ceramic floor patch")
	check(pm.portals[0].normal().dot(Vector3.UP) > 0.99, "floor rift faces up")
	# two rifts must not overlap: fire the other colour at the same spot
	await fire_at(1, Vector3(-3, 3, -4), Vector3(-3, 0, -7))
	if pm.portals[1].placed and pm.portals[1].normal().dot(Vector3.UP) > 0.99:
		var d: float = pm.portals[0].global_position.distance_to(pm.portals[1].global_position)
		check(d > 1.0, "overlapping rifts pushed apart (d=%.2f)" % d)

func _wall_pair() -> void:
	await fire_at(0, Vector3(0, 1.6, 0), Vector3(10, 1.6, 0))
	await fire_at(1, Vector3(0, 1.6, 0), Vector3(0, 1.6, -10))

func t_walk() -> void:
	await build(TEST_LEVEL)
	await _wall_pair()
	var pm: PortalManager = main.portals
	check(pm.is_linked(), "both rifts placed for walk test")
	var east: Portal = pm.portals[0]
	var north: Portal = pm.portals[1]
	pose(Vector3(7, 1.6, east.global_position.z), Vector3(10, 1.6, east.global_position.z))
	await frames(4)
	var p: Player = main.player
	var tp0 := p.teleport_count
	var went := await walk(Vector2(0, -1), 3.0, func() -> bool: return p.teleport_count > tp0)
	if not check(went, "player walked through east rift (pos %s)" % p.global_position):
		return
	check(north.local_of(p.global_position).z > 0.0, "player emerged in front of north rift")
	check(absf(p.global_position.x - north.global_position.x) < 0.6, "player centred on north rift x")
	check(forward().dot(Vector3.BACK) > 0.9, "player now faces out of north rift (+z), fwd=%s" % forward())
	await walk(Vector2(0, -1), 0.8)
	await frames(30)
	check(p.global_position.z > -9.0 and p.global_position.y > 0.5 and p.global_position.y < 1.4, "player walked clear of the rift onto the floor (%s)" % p.global_position)
	check(p.teleport_count == tp0 + 1, "no double teleport")

func t_walk_back() -> void:
	await build(TEST_LEVEL)
	await _wall_pair()
	var pm: PortalManager = main.portals
	var north: Portal = pm.portals[1]
	var p: Player = main.player
	pose(Vector3(north.global_position.x, 1.6, -7), Vector3(north.global_position.x, 1.6, -10))
	await frames(4)
	var tp0 := p.teleport_count
	check(await walk(Vector2(0, -1), 3.0, func() -> bool: return p.teleport_count > tp0), "walked into north rift")
	check(p.global_position.x < 10.0 and p.global_position.x > 8.5, "came out of east rift (%s)" % p.global_position)
	# turn around and walk straight back in
	p.yaw += PI
	await frames(2)
	var tp1 := p.teleport_count
	check(await walk(Vector2(0, -1), 3.0, func() -> bool: return p.teleport_count > tp1), "walked back through east rift")
	check(p.global_position.z > -10.0 and p.global_position.z < -8.5, "back out of north rift (%s)" % p.global_position)

func t_fling() -> void:
	await build(TEST_LEVEL)
	var pm: PortalManager = main.portals
	check(await fire_at(0, Vector3(-3, 3, -4), Vector3(-3, 0, -7)), "floor rift for fling")
	check(await fire_at(1, Vector3(0, 1.6, 0), Vector3(10, 1.4, 0)), "wall rift for fling")
	var floor_r: Portal = pm.portals[0]
	var p: Player = main.player
	var fp := floor_r.global_position
	pose(fp + Vector3(0, 6.5, 0), fp + Vector3(0, 0, -3))
	var tp0 := p.teleport_count
	var vmax := 0.0
	var went := false
	for i in int(2.5 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if p.teleport_count > tp0:
			went = true
			break
	if not check(went, "fell into floor rift (pos %s vel %s floor %s dead %s rifts %s / %s linked %s)" % [p.global_position, p.velocity, p.is_on_floor(), p.dead, floor_r.global_position, pm.portals[1].global_position, pm.is_linked()]):
		return
	await frames(6)
	vmax = -p.velocity.x
	check(vmax > 8.0, "flung out of east wall with speed (vx=%.1f)" % -p.velocity.x)
	await seconds(2.5)
	check(p.global_position.x < 7.0 and p.is_on_floor(), "landed in the room after the fling (%s)" % p.global_position)
	check(p.global_position.y > 0.5 and p.global_position.y < 1.4, "player on floor height after fling")

func t_cube_carry() -> void:
	await build(TEST_LEVEL)
	await _wall_pair()
	var pm: PortalManager = main.portals
	var east: Portal = pm.portals[0]
	var p: Player = main.player
	var cube: Cube = main.builder.cubes[0]
	cube.global_position = Vector3(7.6, 0.35, east.global_position.z)
	cube.linear_velocity = Vector3.ZERO
	cube.reset_physics_interpolation()
	await frames(20)
	pose(Vector3(6.2, 1.6, east.global_position.z), cube.global_position)
	await frames(4)
	p.interact()
	await frames(30)
	check(cube.is_held(), "picked up cube")
	p.pitch = 0.0
	await frames(30)
	var tp0 := p.teleport_count
	check(await walk(Vector2(0, -1), 3.0, func() -> bool: return p.teleport_count > tp0), "walked through rift holding cube")
	await walk(Vector2(0, -1), 0.6)
	await frames(60)
	check(cube.is_held(), "still holding cube after rift")
	check(cube.global_position.distance_to(p.eye_position()) < 2.6, "cube followed the player through (d=%.2f)" % cube.global_position.distance_to(p.eye_position()))
	check(cube.global_position.z > -10.0, "cube is in the room, not inside the wall (%s)" % cube.global_position)

func t_cube_drop() -> void:
	await build(TEST_LEVEL)
	var pm: PortalManager = main.portals
	check(await fire_at(0, Vector3(-3, 3, -4), Vector3(-3, 0, -7)), "floor rift for cube drop")
	check(await fire_at(1, Vector3(0, 1.6, 0), Vector3(10, 1.4, 0)), "wall rift for cube drop")
	pose(Vector3(0, 1.6, 4), Vector3(0, 1.6, 0))
	var cube: Cube = main.builder.cubes[0]
	cube.global_position = pm.portals[0].global_position + Vector3(0, 4.0, 0)
	cube.linear_velocity = Vector3.ZERO
	cube.angular_velocity = Vector3.ZERO
	cube.reset_physics_interpolation()
	await seconds(3.0)
	check(cube.global_position.x < 9.4 and cube.global_position.y > 0.0 and cube.global_position.y < 2.5, "cube fell through floor rift and came out of the wall (%s)" % cube.global_position)
	check(not cube.dissolving, "cube did not get destroyed")

func t_recursion() -> void:
	await build(TEST_LEVEL)
	await fire_at(0, Vector3(0, 1.6, -3.5), Vector3(10, 1.6, -3.5))
	await fire_at(1, Vector3(0, 1.6, -3.5), Vector3(-10, 1.6, -3.7))
	var pm: PortalManager = main.portals
	check(pm.is_linked(), "facing rifts placed")
	var a: Portal = pm.portals[0]
	pose(a.global_position + Vector3(-3.0, 0.0, 0.0), a.global_position)
	await frames(10)
	await get_tree().process_frame
	await get_tree().process_frame
	check(a.rendered_levels == 3, "facing rifts recurse to depth 3 (got %d)" % a.rendered_levels)

func t_exit() -> void:
	await build(TEST_LEVEL)
	pose(Vector3(-8, 1.6, 5), Vector3(-12, 1.6, 5))
	await frames(4)
	check(await walk(Vector2(0, -1), 5.0, func() -> bool: return _exit_hits > 0), "exit door opens and exit trigger fires")

func t_death() -> void:
	await build(TEST_LEVEL)
	pose(Vector3(6.5, 1.6, 6.5), Vector3(6.5, 0, 8))
	main.player.global_position = Vector3(6.5, 0.5, 7)
	var died := false
	for i in int(3.0 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if _deaths > 0:
			died = true
			break
	check(died, "falling into slag kills the player")

## Sanity checks for every chamber: builds without errors, the player starts on a
## floor, there is an exit, and the rift-capable surfaces exist.
func t_levels() -> void:
	for i in 10:
		await build(i)
		var b: LevelBuilder = main.builder
		var p: Player = main.player
		await frames(20)
		check(p.is_on_floor(), "L%d: player starts on the floor (%s)" % [i + 1, p.global_position])
		check(b.exit_area != null, "L%d: has an exit" % [i + 1])
		var n := 0
		for bx: Dictionary in b.boxes:
			if bx.portalable:
				n += 1
		check(n > 0, "L%d: has rift-capable surfaces" % [i + 1])

## Replays a chamber's scripted solution (builder.solution) and expects the exit.
func t_solve(i: int) -> void:
	await build(i)
	var b: LevelBuilder = main.builder
	if not check(b.solution.size() > 0, "L%d has a scripted solution" % [i + 1]):
		return
	var runner := SolutionRunner.new(self)
	var ok: bool = await runner.run(b.solution)
	check(ok, "L%d solution: %s" % [i + 1, runner.error])
	if not ok:
		for n in main.builder.props.get_children():
			if n is Laser:
				print("  laser segs: ", n.last_segs, " ends on ", n.last_collider)
			elif n is Cube:
				print("  cube ", n.global_position, " fwd ", -n.global_transform.basis.z, " lens ", n.lens, " held ", n.is_held())
		for p: Portal in main.portals.portals:
			print("  rift ", p.index, " placed ", p.placed, " at ", p.global_position, " n ", p.normal())
	check(_exit_hits > 0 or ok == false, "L%d reached the exit" % [i + 1])
	check(_deaths == 0, "L%d: player died during solution" % [i + 1])


# ----------------------------------------------------------------- game flow

func _wait_state(st: String, timeout := 6.0) -> bool:
	var t := 0.0
	while t < timeout:
		if main.state == st and not main._busy:
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return false

## Menu -> chamber -> pause/resume -> restart -> settings -> death -> exit -> next
## chamber -> last chamber -> ending -> main menu, through the game's own handlers.
func t_flow() -> void:
	Game.exit_reached.connect(main._on_exit)
	Game.player_died.connect(main._on_died)
	main.show_menu()
	await frames(30)
	check(main.state == "menu" and main.player == null and main.builder != null, "menu shows a showcase chamber without a player")
	check(main.ui.menu_root != null and main.ui.menu_root.is_inside_tree(), "main menu visible")
	main.ui.start_level.emit(0)
	check(await _wait_state("play"), "start chamber 1 from the menu")
	check(main.level_index == 0 and main.player != null, "chamber 1 has a player")
	check(main.ui.menu_root == null or not main.ui.menu_root.is_inside_tree(), "menu hidden while playing")
	# pause / resume
	get_tree().paused = true
	main.ui.show_pause()
	await frames(5)
	main.ui.resume_requested.emit()
	await frames(5)
	check(not get_tree().paused, "resume unpauses")
	# restart from pause
	get_tree().paused = true
	main.ui.show_pause()
	main.ui.restart_requested.emit()
	check(await _wait_state("play"), "restart chamber")
	check(not get_tree().paused and main.level_index == 0, "restart keeps the chamber and unpauses")
	# settings applied live
	if main.rt_fx:
		Game.set_setting("raytracing", false)
		check(not main.rt_fx.enabled and main.env_node.environment.ssr_enabled, "ray tracing off falls back to SSR")
		Game.set_setting("raytracing", true)
		check(main.rt_fx.enabled and not main.env_node.environment.ssr_enabled, "ray tracing back on")
	Game.set_setting("gi", 0)
	check(main.gi_node == null or not main.gi_node.visible, "GI off hides the voxel GI")
	Game.set_setting("gi", 1)
	check(main.gi_node != null and main.gi_node.visible and main.gi_node.subdiv == VoxelGI.SUBDIV_128, "GI high bakes a 128 volume")
	Game.set_setting("gi", 2)
	check(main.gi_node != null and main.gi_node.visible and main.gi_node.subdiv == VoxelGI.SUBDIV_256, "GI ultra bakes a 256 volume")
	Game.set_setting("portal_depth", 1)
	await frames(3)
	Game.set_setting("portal_depth", 3)
	# death reloads the chamber
	Game.player_died.emit()
	check(await _wait_state("play"), "death reloads the chamber")
	check(main.level_index == 0, "death stays in the chamber")
	# exit advances
	Game.exit_reached.emit()
	await frames(10)
	check(main.state == "transition", "exit starts the transition")
	check(await _wait_state("play", 8.0) and main.level_index == 1, "exit advances to chamber 2")
	# last chamber -> ending -> menu
	main.start_level(Game.LEVEL_COUNT - 1)
	check(await _wait_state("play"), "start last chamber")
	Game.exit_reached.emit()
	check(await _wait_state("ending", 8.0), "finishing the last chamber shows the ending")
	check(main.player == null and main.ui.menu_root != null, "ending screen over the showcase")
	main.ui.menu_requested.emit()
	check(await _wait_state("menu"), "ending returns to the main menu")
	Game.exit_reached.disconnect(main._on_exit)
	Game.player_died.disconnect(main._on_died)
