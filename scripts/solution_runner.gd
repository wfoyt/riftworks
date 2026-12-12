class_name SolutionRunner
extends RefCounted
## Replays a scripted chamber solution with bot input. Steps (arrays):
##   ["pose", eye, target]                 put the player's eye at `eye` looking at target
##   ["fire", idx, target]                 aim from the current eye at target and fire
##   ["look", target]                      aim at a world point
##   ["walk_to", point, timeout]           walk (steering) to a world xz point
##   ["walk", Vector2 dir, seconds]        walk with fixed bot input
##   ["through", timeout, speed]           walk forward until the next rift passage
##   ["until", Callable, timeout]          wait for a condition
##   ["jump"]  ["interact"]  ["wait", s]
##   ["until_held", bool, timeout]         wait for the held state
##   ["active", id, timeout]               wait for a logic id (button...) to be active
##   ["exit", timeout]                     walk forward until the exit trigger fires

var t: Node
var error := ""

func _init(tests: Node) -> void:
	t = tests

func run(steps: Array) -> bool:
	var p: Player = t.main.player
	for i in steps.size():
		var s: Array = steps[i]
		var op: String = s[0]
		var ok := true
		match op:
			"pose":
				t.pose(s[1], s[2])
				await t.frames(3)
			"look":
				_look(p, s[1])
				await t.frames(2)
			"fire":
				_look(p, s[2])
				await t.frames(2)
				var res: Dictionary = p.fire(int(s[1]))
				await t.frames(4)
				ok = bool(res.get("ok", false))
			"walk_to":
				ok = await _walk_to(p, s[1], float(s[2]) if s.size() > 2 else 6.0)
			"walk":
				await t.walk(s[1], float(s[2]))
			"through":
				var tp0 := p.teleport_count
				var spd := float(s[2]) if s.size() > 2 else 1.0
				ok = await t.walk(Vector2(0, -spd), float(s[1]) if s.size() > 1 else 4.0, func() -> bool: return p.teleport_count > tp0)
			"until":
				ok = await _until(s[1], float(s[2]) if s.size() > 2 else 10.0)
			"jump":
				p.bot_jump = true
				await t.frames(2)
			"interact":
				p.interact()
				await t.frames(20)
			"wait":
				await t.seconds(float(s[1]))
			"until_held":
				ok = await _until(func() -> bool: return (p.held != null) == bool(s[1]), float(s[2]) if s.size() > 2 else 2.0)
			"active":
				var id: String = s[1]
				ok = await _until(func() -> bool: return t.main.builder.logic.has(id) and t.main.builder.logic[id].active, float(s[2]) if s.size() > 2 else 4.0)
			"exit":
				ok = await t.walk(Vector2(0, -1), float(s[1]) if s.size() > 1 else 6.0, func() -> bool: return t._exit_hits > 0)
			_:
				ok = false
		if p.dead:
			error = "player died at step %d %s" % [i, str(s)]
			return false
		if not ok:
			error = "step %d %s failed (player at %s)" % [i, str(s), p.global_position]
			return false
	return true

func _look(p: Player, target: Vector3) -> void:
	var d := (target - p.eye_position()).normalized()
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))

func _until(cond: Callable, timeout: float) -> bool:
	var n := int(timeout * Engine.physics_ticks_per_second)
	for i in n:
		if cond.call():
			return true
		await t.get_tree().physics_frame
	return cond.call()

func _walk_to(p: Player, point: Vector3, timeout: float) -> bool:
	var n := int(timeout * Engine.physics_ticks_per_second)
	for i in n:
		var d := point - p.global_position
		d.y = 0.0
		if d.length() < 0.15:
			p.bot_move = Vector2.ZERO
			return true
		p.yaw = atan2(-d.x, -d.z)
		p.bot_move = Vector2(0, -1) * clampf(d.length() / 0.6, 0.35, 1.0)
		await t.get_tree().physics_frame
	p.bot_move = Vector2.ZERO
	return false
