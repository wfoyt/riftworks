class_name LaserReceiver
extends Node3D
## Wall-mounted beam catcher. Active while a beam is hitting it.

var id := ""
var active := false
var _last_hit := -100
var _glow := 0.0
var core_mat: ShaderMaterial
var ring_mat: ShaderMaterial
var light: OmniLight3D

static func create(b: LevelBuilder, pos: Vector3, normal: Vector3, receiver_id: String) -> LaserReceiver:
	var r := LaserReceiver.new()
	r.id = receiver_id
	b.props.add_child(r)
	r.global_transform = Transform3D(LevelBuilder._basis_from_normal(normal), pos)
	b.logic[receiver_id] = r
	return r

func _ready() -> void:
	name = "Receiver_" + id
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(1.3, 1.3, 0.14)
	plate.mesh = pb
	plate.position = Vector3(0, 0, 0.05)
	plate.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
	add_child(plate)
	# faceted catcher dome
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.5
	sm.radial_segments = 12
	sm.rings = 4
	sm.is_hemisphere = true
	dome.mesh = sm
	dome.rotation = Vector3(PI * 0.5, 0, 0)
	dome.position = Vector3(0, 0, 0.1)
	core_mat = ShaderMaterial.new()
	core_mat.shader = load("res://shaders/emissive.gdshader")
	core_mat.set_shader_parameter("pattern", 1)
	core_mat.set_shader_parameter("color", Vector3(0.35, 0.08, 0.05))
	core_mat.set_shader_parameter("energy", 0.6)
	dome.material_override = core_mat
	add_child(dome)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.5
	tm.outer_radius = 0.56
	tm.rings = 40
	tm.ring_segments = 8
	ring.mesh = tm
	ring.rotation = Vector3(PI * 0.5, 0, 0)
	ring.position = Vector3(0, 0, 0.13)
	ring_mat = ShaderMaterial.new()
	ring_mat.shader = load("res://shaders/emissive.gdshader")
	ring_mat.set_shader_parameter("pattern", 1)
	ring_mat.set_shader_parameter("color", Vector3(0.9, 0.2, 0.12))
	ring_mat.set_shader_parameter("energy", 2.5)
	ring.material_override = ring_mat
	add_child(ring)
	var body := StaticBody3D.new()
	body.collision_layer = Game.L_WORLD
	body.collision_mask = 0
	body.set_meta("receiver", self)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(1.3, 1.3, 0.5)
	cs.shape = sh
	cs.position = Vector3(0, 0, 0.15)
	body.add_child(cs)
	add_child(body)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.4, 0.2)
	light.light_energy = 0.0
	light.omni_range = 4.0
	light.position = Vector3(0, 0, 0.6)
	add_child(light)

func beam_hit() -> void:
	_last_hit = Engine.get_physics_frames()

func _physics_process(delta: float) -> void:
	var on := Engine.get_physics_frames() - _last_hit <= 3
	if on != active:
		active = on
		Sfx.play3d("button_on" if on else "button_off", global_position, -6.0)
		ring_mat.set_shader_parameter("color", Vector3(0.35, 0.95, 1.0) if on else Vector3(0.9, 0.2, 0.12))
	_glow = move_toward(_glow, 1.0 if on else 0.0, delta * 3.0)
	core_mat.set_shader_parameter("color", Vector3(0.35, 0.08, 0.05).lerp(Vector3(1.0, 0.45, 0.2), _glow))
	core_mat.set_shader_parameter("energy", lerpf(0.6, 9.0, _glow))
	light.light_energy = _glow * 2.5
