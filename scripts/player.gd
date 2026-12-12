class_name Player
extends CharacterBody3D

signal fired(index: int, result: Dictionary)
## First-person controller with rift travel, momentum-preserving air control,
## object carrying and the rift projector.

const RADIUS := 0.3
const HEIGHT := 1.75
const EYE := 0.72
const WALK := 5.0
const GROUND_ACCEL := 55.0
const FRICTION := 9.0
const AIR_ACCEL := 40.0
const AIR_WISH := 1.4
const JUMP_V := 5.6
const GRAVITY := 15.0
const TERMINAL := 34.0
const HOLD_DIST := 1.65
const PICK_DIST := 2.6

var portals: PortalManager
var camera: Camera3D
var gun: Node3D
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var held: Node = null
var dead := false
var input_enabled := true
var has_gun := true
var traveler_base_mask := Game.L_WORLD | Game.L_PROPS
var _cam_xf := Transform3D()
var _fire_cool := 0.0
var _land_kick := 0.0
var _was_on_floor := true
var _step_accum := 0.0
var _air_time := 0.0
var _last_teleport := -10.0
var teleport_count := 0
var damage := 0.0
var _burn_frame := -10
# automation / bot input (tests): same convention as Input.get_vector (y < 0 = forward)
var bot_move := Vector2.ZERO
var bot_jump := false

func _init() -> void:
	name = "Player"
	collision_layer = Game.L_PLAYER
	collision_mask = traveler_base_mask
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.25
	safe_margin = 0.01
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_ADD_VELOCITY
	add_to_group("player")
	add_to_group("presses_button")
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	cs.shape = cap
	add_child(cs)

func setup(pm: PortalManager, cam: Camera3D, start: Vector3, start_yaw: float) -> void:
	portals = pm
	camera = cam
	global_position = start + Vector3.UP * (HEIGHT * 0.5 + 0.02)
	yaw = start_yaw
	pitch = 0.0
	velocity = Vector3.ZERO
	portals.register(self)
	reset_physics_interpolation()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_update_camera()

func traveler_center() -> Vector3:
	return global_position

func eye_position() -> Vector3:
	return global_position + Vector3.UP * EYE

func look_basis() -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)

## Transform used for aiming (physics-time, rift-remapped).
func aim_transform() -> Transform3D:
	var eye := Transform3D(look_basis(), eye_position())
	return portals.remap_eye(eye, global_position)

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens: float = Game.settings.get("mouse_sens", 0.11) * 0.01
		var inv := -1.0 if Game.settings.get("invert_y", false) else 1.0
		yaw -= event.relative.x * sens
		pitch = clampf(pitch - event.relative.y * sens * inv, deg_to_rad(-89.0), deg_to_rad(89.0))
		if gun and gun.has_method("add_sway"):
			gun.add_sway(event.relative)
	elif event.is_action_pressed("fire_primary"):
		_fire(0)
	elif event.is_action_pressed("fire_secondary"):
		_fire(1)
	elif event.is_action_pressed("interact"):
		_interact()

func fire(idx: int) -> Dictionary:
	_fire_cool = 0.0
	return _fire(idx)

func interact() -> void:
	_interact()

func _fire(idx: int) -> Dictionary:
	if not has_gun or _fire_cool > 0.0 or not portals.enabled:
		return {}
	_fire_cool = 0.22
	if held:
		_drop()
	var xf := aim_transform()
	var res := portals.fire(idx, xf.origin, -xf.basis.z, [get_rid()])
	if gun and gun.has_method("on_fire"):
		gun.on_fire(idx, res)
	fired.emit(idx, res)
	Sfx.play("fire_a" if idx == 0 else "fire_b", -3.0)
	return res

func _interact() -> void:
	if held:
		_drop()
		return
	var xf := aim_transform()
	var r := portals.trace(xf.origin, -xf.basis.z, PICK_DIST, Game.L_WORLD | Game.L_PROPS, [get_rid()])
	var c = r.collider
	if r.hit and c is Node and (c as Node).has_method("pick_up"):
		held = c
		c.pick_up(self)
		Sfx.play("pickup", -6.0)
	else:
		Sfx.play("deny", -10.0)

func _drop() -> void:
	if held and is_instance_valid(held):
		held.drop()
		Sfx.play("drop", -8.0)
	held = null

## Called every physics frame a laser beam touches the player.
func laser_damage(delta: float) -> void:
	if dead:
		return
	_burn_frame = Engine.get_physics_frames()
	damage += delta * 1.5
	if damage >= 1.0:
		on_killed()

func force_drop() -> void:
	held = null

func on_killed() -> void:
	if dead:
		return
	dead = true
	_drop()
	Game.player_died.emit()

func _physics_process(delta: float) -> void:
	_fire_cool = maxf(0.0, _fire_cool - delta)
	if Engine.get_physics_frames() - _burn_frame > 2:
		damage = maxf(0.0, damage - delta * 0.7)
	var wish := Vector3.ZERO
	if input_enabled and not dead:
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if bot_move != Vector2.ZERO:
			iv = bot_move
		wish = Basis(Vector3.UP, yaw) * Vector3(iv.x, 0.0, iv.y)
		if wish.length() > 1.0:
			wish = wish.normalized()
	var on_floor := is_on_floor()
	if on_floor:
		var hv := Vector3(velocity.x, 0.0, velocity.z)
		var speed := hv.length()
		if speed > 0.0:
			var drop := maxf(speed, 2.0) * FRICTION * delta
			hv *= maxf(speed - drop, 0.0) / speed
		hv = _accelerate(hv, wish, WALK, GROUND_ACCEL, delta)
		velocity.x = hv.x
		velocity.z = hv.z
		if input_enabled and not dead and (bot_jump or Input.is_action_just_pressed("jump")):
			bot_jump = false
			velocity.y = JUMP_V
			Sfx.play("jump", -14.0)
		_air_time = 0.0
	else:
		var hv2 := Vector3(velocity.x, 0.0, velocity.z)
		hv2 = _accelerate(hv2, wish, AIR_WISH, AIR_ACCEL, delta)
		velocity.x = hv2.x
		velocity.z = hv2.z
		_air_time += delta
	velocity.y = maxf(velocity.y - GRAVITY * delta, -TERMINAL)
	if velocity.length() > 40.0:
		velocity = velocity.normalized() * 40.0
	velocity = portals.assist(global_position, velocity, delta)
	var pre_v := velocity
	move_and_slide()
	# push loose props
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		var o := col.get_collider()
		if o is RigidBody3D and o != held:
			var n := col.get_normal()
			if n.y < 0.7:
				(o as RigidBody3D).apply_central_impulse(-n * minf(pre_v.length(), 4.0) * 6.0 * delta * 10.0)
	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor and pre_v.y < -4.0:
		_land_kick = clampf(-pre_v.y / 20.0, 0.0, 1.0)
		Sfx.play("land", -12.0 + 6.0 * _land_kick)
	_was_on_floor = now_floor
	if now_floor:
		var hs := Vector2(velocity.x, velocity.z).length()
		_step_accum += hs * delta
		if _step_accum > 2.1:
			_step_accum = 0.0
			Sfx.play("step", -20.0)
	_update_held(delta)

func _accelerate(v: Vector3, wish: Vector3, max_speed: float, accel: float, delta: float) -> Vector3:
	if wish.length() < 0.01:
		return v
	var wd := wish.normalized()
	var target := max_speed * wish.length()
	var cur := v.dot(wd)
	var add := target - cur
	if add <= 0.0:
		return v
	return v + wd * minf(accel * delta * target, add)

func _update_held(_delta: float) -> void:
	if held == null:
		return
	if not is_instance_valid(held) or not held.is_inside_tree():
		held = null
		return
	var xf := aim_transform()
	var fwd := -xf.basis.z
	var pp := portals.path_point(xf.origin, fwd, HOLD_DIST, Game.L_WORLD, [get_rid(), held.get_rid()], 0.45)
	var target: Vector3 = pp.position
	var acc: Transform3D = pp.xform
	var tb: Basis = acc.basis * Basis(Vector3.UP, yaw)
	# The hold point may lie beyond a rift. Steer the object in whichever space it
	# currently occupies: through-the-rift target, or the same point mapped back
	# into the player's side (behind the entry rift, so it slides in and across).
	var hp: Vector3 = held.global_position
	if acc != Transform3D():
		var inv := acc.affine_inverse()
		var near_t: Vector3 = inv * target
		if hp.distance_to(near_t) < hp.distance_to(target):
			target = near_t
			tb = Basis(Vector3.UP, yaw)
	held.hold_target = target
	held.hold_basis = tb.orthonormalized()
	if hp.distance_to(target) > 3.0:
		_drop()

func portal_teleport(T: Transform3D, exit: Portal) -> void:
	var new_center := T * global_position
	# keep the capsule inside the exit hole so it never overlaps the rim
	var l := exit.local_of(new_center)
	var eb := exit.global_transform.basis
	var half_line := HEIGHT * 0.5 - RADIUS
	var ext_x := RADIUS + half_line * absf(eb.x.dot(Vector3.UP))
	var ext_y := RADIUS + half_line * absf(eb.y.dot(Vector3.UP))
	l.x = clampf(l.x, -maxf(Portal.HW - ext_x, 0.0), maxf(Portal.HW - ext_x, 0.0))
	l.y = clampf(l.y, -maxf(Portal.HH - ext_y, 0.0), maxf(Portal.HH - ext_y, 0.0))
	l.z = maxf(l.z, 0.02)
	new_center = exit.global_transform * l
	velocity = T.basis * velocity
	# minimum exit speed so you always clear the rift
	var vn := velocity.dot(exit.normal())
	if vn < 1.5:
		velocity += exit.normal() * (1.5 - vn)
	var lb := look_basis()
	var nb := T.basis * lb
	var f := -nb.z
	yaw = atan2(-f.x, -f.z)
	pitch = clampf(asin(clampf(f.y, -1.0, 1.0)), deg_to_rad(-89.0), deg_to_rad(89.0))
	# residual roll so the view rotates back upright smoothly
	var upright := look_basis()
	var cur_up := nb.y
	var r := atan2(cur_up.dot(upright.x), cur_up.dot(upright.y))
	roll = r
	global_position = new_center
	reset_physics_interpolation()
	_last_teleport = Time.get_ticks_msec() / 1000.0
	teleport_count += 1
	if gun and gun.has_method("on_teleport"):
		gun.on_teleport()

func _process(delta: float) -> void:
	roll = lerpf(roll, 0.0, 1.0 - exp(-delta * 7.0))
	_land_kick = move_toward(_land_kick, 0.0, delta * 3.0)
	_update_camera()

func _update_camera() -> void:
	if camera == null:
		return
	var origin := get_global_transform_interpolated().origin + Vector3.UP * (EYE - _land_kick * 0.12)
	var b := look_basis() * Basis(Vector3.FORWARD, roll)
	var eye := Transform3D(b, origin)
	_cam_xf = portals.remap_eye(eye, get_global_transform_interpolated().origin)
	camera.global_transform = _cam_xf
