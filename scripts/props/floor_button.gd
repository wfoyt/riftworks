class_name FloorButton
extends Node3D
## Pressure plate. Active while the player or a (released) cube rests on it.

var id := ""
var active := false
var area: Area3D
var plate: MeshInstance3D
var ring_mat: ShaderMaterial
var _bodies: Array = []
var _press := 0.0

static func create(b: LevelBuilder, pos: Vector3, button_id: String) -> FloorButton:
	var fb := FloorButton.new()
	fb.id = button_id
	fb.position = pos
	b.props.add_child(fb)
	b.logic[button_id] = fb
	return fb

func _ready() -> void:
	var base := StaticBody3D.new()
	base.collision_layer = Game.L_WORLD
	base.collision_mask = 0
	add_child(base)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.95
	cyl.height = 0.1
	cs.shape = cyl
	cs.position = Vector3(0, 0.05, 0)
	base.add_child(cs)
	var bm := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.95
	bc.bottom_radius = 1.0
	bc.height = 0.1
	bc.radial_segments = 48
	bm.mesh = bc
	bm.position = Vector3(0, 0.05, 0)
	bm.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
	add_child(bm)
	plate = MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.72
	pc.bottom_radius = 0.74
	pc.height = 0.08
	pc.radial_segments = 48
	plate.mesh = pc
	plate.position = Vector3(0, 0.12, 0)
	plate.material_override = LevelBuilder.material(LevelBuilder.M_METAL)
	add_child(plate)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.78
	tm.outer_radius = 0.84
	tm.rings = 48
	tm.ring_segments = 8
	ring.mesh = tm
	ring.position = Vector3(0, 0.1, 0)
	ring.scale = Vector3(1, 0.4, 1)
	ring_mat = ShaderMaterial.new()
	ring_mat.shader = load("res://shaders/emissive.gdshader")
	ring_mat.set_shader_parameter("pattern", 1)
	ring_mat.set_shader_parameter("energy", 6.0)
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	_set_color(false)
	area = Area3D.new()
	area.collision_layer = Game.L_TRIGGER
	area.collision_mask = Game.L_PLAYER | Game.L_PROPS
	var acs := CollisionShape3D.new()
	var ac := CylinderShape3D.new()
	ac.radius = 0.68
	ac.height = 0.5
	acs.shape = ac
	acs.position = Vector3(0, 0.3, 0)
	area.add_child(acs)
	add_child(area)
	area.body_entered.connect(func(bd: Node3D) -> void:
		if bd.is_in_group("presses_button") and not _bodies.has(bd):
			_bodies.append(bd))
	area.body_exited.connect(func(bd: Node3D) -> void:
		_bodies.erase(bd))

func _set_color(on: bool) -> void:
	var c := Color(0.3, 1.0, 0.85) if on else Color(1.0, 0.25, 0.12)
	ring_mat.set_shader_parameter("color", Vector3(c.r, c.g, c.b))

func _physics_process(delta: float) -> void:
	var now := false
	for bd in _bodies:
		if not is_instance_valid(bd):
			continue
		if bd.has_method("is_held") and bd.is_held():
			continue
		if bd is Cube and (bd as Cube).dissolving:
			continue
		now = true
		break
	if now != active:
		active = now
		_set_color(active)
		Sfx.play3d("button_on" if active else "button_off", global_position)
	_press = move_toward(_press, 1.0 if active else 0.0, delta * 8.0)
	plate.position.y = 0.12 - 0.045 * _press
