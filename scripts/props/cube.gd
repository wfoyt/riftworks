class_name Cube
extends RigidBody3D
## Carryable weighted cube. Travels through rifts.

const SIZE := 0.62

var spawn_xf := Transform3D()
var holder: Node = null
var hold_target := Vector3.ZERO
var hold_basis := Basis()
var traveler_base_mask := Game.L_WORLD | Game.L_PROPS | Game.L_PLAYER
var portals: PortalManager
var mat: ShaderMaterial
var dissolving := false
var lens := false      # redirects laser beams along its facing
var lit := false
var _dissolve_t := 0.0
var _impact_cool := 0.0

static var _mesh: Mesh

static func create(b: LevelBuilder, pos: Vector3, pm: PortalManager, is_lens := false, yaw := 0.0) -> Cube:
	var c := Cube.new()
	c.portals = pm
	c.lens = is_lens
	if is_lens:
		c.mat.set_shader_parameter("lens", 1.0)
		c.mat.set_shader_parameter("glow_color", Color(1.0, 0.55, 0.25))
	c.spawn_xf = Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * (SIZE * 0.5 + 0.02))
	b.props.add_child(c)
	c.global_transform = c.spawn_xf
	b.cubes.append(c)
	pm.register(c)
	return c

func _init() -> void:
	name = "Cube"
	mass = 22.0
	collision_layer = Game.L_PROPS
	collision_mask = traveler_base_mask
	continuous_cd = true
	can_sleep = true
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp = 0.05
	angular_damp = 0.4
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.8
	physics_material_override.bounce = 0.05
	add_to_group("cubes")
	add_to_group("presses_button")
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3.ONE * SIZE
	cs.shape = sh
	add_child(cs)
	var mi := MeshInstance3D.new()
	if _mesh == null:
		if ResourceLoader.exists("res://assets/cube.glb"):
			_mesh = _extract_mesh(load("res://assets/cube.glb"))
		if _mesh == null:
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE * SIZE
			_mesh = bm
	mi.mesh = _mesh
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/cube.gdshader")
	mat.set_shader_parameter("half_extent", SIZE * 0.5)
	mi.material_override = mat
	add_child(mi)
	body_entered.connect(_on_body_entered)

static func _extract_mesh(scene: PackedScene) -> Mesh:
	if scene == null:
		return null
	var inst := scene.instantiate()
	var found: Mesh = null
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		found = (n as MeshInstance3D).mesh
		break
	inst.free()
	return found

## Direction a lens cube re-emits a beam: its facing (-Z), snapped to the nearest
## horizontal axis so beams stay true to the chamber grid.
func beam_dir() -> Vector3:
	var f := -global_transform.basis.z
	f.y = 0.0
	if f.length() < 0.1:
		f = -global_transform.basis.x
		f.y = 0.0
	if absf(f.x) >= absf(f.z):
		return Vector3(signf(f.x), 0, 0)
	return Vector3(0, 0, signf(f.z))

func traveler_center() -> Vector3:
	return global_position

func pick_up(p: Node) -> void:
	if dissolving:
		return
	holder = p
	gravity_scale = 0.0
	sleeping = false
	add_collision_exception_with(p)
	hold_target = global_position
	hold_basis = global_transform.basis

func drop() -> void:
	if holder and is_instance_valid(holder):
		remove_collision_exception_with(holder)
	holder = null
	gravity_scale = 1.0
	linear_velocity = linear_velocity.limit_length(6.0)

func is_held() -> bool:
	return holder != null

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if holder == null:
		return
	var to := hold_target - state.transform.origin
	var v := to * 16.0
	if v.length() > 22.0:
		v = v.normalized() * 22.0
	state.linear_velocity = v
	var q := (hold_basis * state.transform.basis.inverse()).get_rotation_quaternion()
	var ang := q.get_angle()
	if ang > PI:
		ang -= TAU
	var axis := q.get_axis()
	if is_nan(axis.x) or ang == 0.0:
		state.angular_velocity = Vector3.ZERO
	else:
		state.angular_velocity = axis.normalized() * ang * 12.0

func portal_teleport(T: Transform3D, exit: Portal) -> void:
	var xf := T * global_transform
	var l := exit.local_of(xf.origin)
	var r := SIZE * 0.72
	l.x = clampf(l.x, -(Portal.HW - r), Portal.HW - r)
	l.y = clampf(l.y, -(Portal.HH - r), Portal.HH - r)
	l.z = maxf(l.z, 0.02)
	xf.origin = exit.global_transform * l
	var lv := T.basis * linear_velocity
	var av := T.basis * angular_velocity
	global_transform = xf
	linear_velocity = lv
	angular_velocity = av
	reset_physics_interpolation()

func on_killed() -> void:
	dissolve()

func dissolve() -> void:
	if dissolving:
		return
	dissolving = true
	if holder and holder.has_method("force_drop"):
		holder.force_drop()
	holder = null
	gravity_scale = 0.0
	linear_velocity *= 0.1
	Sfx.play3d("dissolve", global_position)

func respawn() -> void:
	dissolving = false
	_dissolve_t = 0.0
	mat.set_shader_parameter("dissolve", 0.0)
	gravity_scale = 1.0
	global_transform = spawn_xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()
	Sfx.play3d("spawn", global_position)

func _physics_process(delta: float) -> void:
	_impact_cool = maxf(0.0, _impact_cool - delta)
	if lens:
		mat.set_shader_parameter("lit", 1.0 if lit else 0.0)
		lit = false
	if dissolving:
		_dissolve_t += delta
		mat.set_shader_parameter("dissolve", clampf(_dissolve_t / 1.2, 0.0, 1.0))
		if _dissolve_t > 1.4:
			respawn()
	elif global_position.y < -60.0:
		respawn()

func _on_body_entered(_b: Node) -> void:
	if _impact_cool > 0.0:
		return
	var s := linear_velocity.length()
	if s > 1.5:
		_impact_cool = 0.15
		Sfx.play3d("impact", global_position, clampf(-22.0 + s * 2.0, -22.0, -4.0))
