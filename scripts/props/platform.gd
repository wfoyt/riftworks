class_name MovingPlatform
extends AnimatableBody3D
## Shuttle platform moving between two points with dwell time at each end.

var a := Vector3.ZERO
var b := Vector3.ZERO
var speed := 2.5
var dwell := 1.6
var size := Vector3(3, 0.4, 3)
var _t := 0.0          # 0..1 along a->b
var _dir := 1.0
var _wait := 0.0
var active_id := ""    # optional logic id that must be active to move
var logic: Dictionary

static func create(bld: LevelBuilder, from: Vector3, to: Vector3, sz := Vector3(3, 0.4, 3), spd := 2.5) -> MovingPlatform:
	var p := MovingPlatform.new()
	p.a = from
	p.b = to
	p.size = sz
	p.speed = spd
	p.logic = bld.logic
	bld.props.add_child(p)
	p.global_position = from
	p._wait = p.dwell
	return p

func _ready() -> void:
	name = "Platform"
	sync_to_physics = true
	collision_layer = Game.L_WORLD
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = Vector3(0, -size.y * 0.5, 0)
	add_child(cs)
	var deck := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	deck.mesh = bm
	deck.position = cs.position
	deck.material_override = LevelBuilder.material(LevelBuilder.M_METAL)
	deck.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	add_child(deck)
	# glowing edge strips and an underside thruster glow
	for sx: float in [-1.0, 1.0]:
		var s := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, 0.05, size.z - 0.2)
		s.mesh = sm
		s.position = Vector3(sx * (size.x * 0.5 - 0.06), 0.0, 0)
		s.material_override = LevelBuilder.emissive_material(Color(0.5, 0.9, 1.0), 6.0, 1)
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(s)
	var under := MeshInstance3D.new()
	var um := BoxMesh.new()
	um.size = Vector3(size.x * 0.6, 0.04, size.z * 0.6)
	under.mesh = um
	under.position = Vector3(0, -size.y - 0.02, 0)
	under.material_override = LevelBuilder.emissive_material(Color(0.5, 0.85, 1.0), 4.0, 1)
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(under)
	var l := OmniLight3D.new()
	l.light_color = Color(0.5, 0.85, 1.0)
	l.light_energy = 0.8
	l.omni_range = 3.5
	l.position = Vector3(0, -size.y - 0.4, 0)
	add_child(l)

## True while parked at end `which` (0 = a, 1 = b) with at least `min_left` s of dwell left.
func at_end(which: int, min_left := 0.0) -> bool:
	return _wait > min_left and ((which == 0 and _t <= 0.0) or (which == 1 and _t >= 1.0))

func _physics_process(delta: float) -> void:
	if active_id != "" and not (logic.has(active_id) and logic[active_id].active):
		return
	if _wait > 0.0:
		_wait -= delta
		return
	var length := a.distance_to(b)
	_t += _dir * speed * delta / maxf(length, 0.01)
	if _t >= 1.0:
		_t = 1.0
		_dir = -1.0
		_wait = dwell
	elif _t <= 0.0:
		_t = 0.0
		_dir = 1.0
		_wait = dwell
	var e := _t * _t * (3.0 - 2.0 * _t)
	global_position = a.lerp(b, e)
