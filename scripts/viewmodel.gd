class_name Viewmodel
extends Node3D
## First-person rift projector. Built procedurally (or from assets/gun.glb).

var player: Player
var base_pos := Vector3(0.16, -0.185, -0.31)
var _sway := Vector2.ZERO
var _sway_target := Vector2.ZERO
var _recoil := 0.0
var _bob_t := 0.0
var _glow_mats: Array[ShaderMaterial] = []
var _cur_color := Color(0.6, 0.85, 1.0)
var _target_color := Color(0.6, 0.85, 1.0)
var _pulse := 0.0
var _light: OmniLight3D
var muzzle: Node3D

func _mat(albedo: Color, metallic: float, rough: float, emission := Color.BLACK, energy := 0.0, brushed := 0.0, cc := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/viewmodel.gdshader")
	m.set_shader_parameter("albedo", Vector3(albedo.r, albedo.g, albedo.b))
	m.set_shader_parameter("metallic", metallic)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("emission_color", Vector3(emission.r, emission.g, emission.b))
	m.set_shader_parameter("emission_energy", energy)
	m.set_shader_parameter("brushed", brushed)
	m.set_shader_parameter("clearcoat", cc)
	return m

func _part(mesh: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.layers = Game.R_VIEWMODEL
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	$Model.add_child(mi)
	return mi

const GUN_MODEL := "res://assets/gun.glb"

func _ready() -> void:
	var model := Node3D.new()
	model.name = "Model"
	model.scale = Vector3.ONE * 0.44
	model.rotation = Vector3(0.03, 0.07, -0.05)
	add_child(model)
	position = base_pos
	var mats := {
		"shell": _mat(Color(0.82, 0.83, 0.85), 0.05, 0.26, Color.BLACK, 0.0, 0.0, 0.7),
		"graphite": _mat(Color(0.075, 0.08, 0.09), 0.75, 0.3, Color.BLACK, 0.0, 1.0),
		"brass": _mat(Color(0.78, 0.6, 0.34), 1.0, 0.22, Color.BLACK, 0.0, 0.5),
		"chrome": _mat(Color(0.92, 0.92, 0.94), 1.0, 0.07),
		"rubber": _mat(Color(0.035, 0.035, 0.04), 0.0, 0.72),
		"glow": _mat(Color(0.0, 0.0, 0.0), 0.0, 0.2, Color(0.6, 0.85, 1.0), 8.0),
		"glass": _mat(Color(0.02, 0.02, 0.025), 0.0, 0.03, Color(0.6, 0.85, 1.0), 1.4, 0.0, 1.0),
	}
	_glow_mats = [mats.glow, mats.glass]
	if ResourceLoader.exists(GUN_MODEL):
		var scene: PackedScene = load(GUN_MODEL)
		var inst := scene.instantiate()
		model.add_child(inst)
		_dress(inst, mats)
	else:
		_build_procedural(mats)
	_finish_ready()

## Assigns materials to the imported model by node-name prefix (shell_, glow_, ...).
func _dress(n: Node, mats: Dictionary) -> void:
	for ch in n.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			var key := String(mi.name).get_slice("_", 0)
			mi.material_override = mats.get(key, mats.graphite)
			mi.layers = Game.R_VIEWMODEL
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_dress(ch, mats)

func _build_procedural(mats: Dictionary) -> void:
	var shell: ShaderMaterial = mats.shell
	var graphite: ShaderMaterial = mats.graphite
	var brass: ShaderMaterial = mats.brass
	var chrome: ShaderMaterial = mats.chrome
	var glow: ShaderMaterial = mats.glow
	var glass: ShaderMaterial = mats.glass
	var cyl := func(r_top: float, r_bot: float, hgt: float, seg := 32) -> CylinderMesh:
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = hgt
		c.radial_segments = seg
		c.rings = 1
		return c
	var X90 := Vector3(PI * 0.5, 0, 0)
	# main body: tapered ceramic shell along -Z
	_part(cyl.call(0.052, 0.068, 0.34), shell, Vector3(0, 0, 0.02), X90)
	_part(cyl.call(0.07, 0.07, 0.05), graphite, Vector3(0, 0, 0.2), X90)
	_part(cyl.call(0.06, 0.07, 0.03), graphite, Vector3(0, 0, -0.16), X90)
	# front emitter collar + glowing ring
	_part(cyl.call(0.075, 0.062, 0.07), graphite, Vector3(0, 0, -0.205), X90)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.052
	tor.outer_radius = 0.066
	tor.rings = 40
	tor.ring_segments = 10
	_part(tor, glow, Vector3(0, 0, -0.245), X90)
	_part(cyl.call(0.03, 0.045, 0.06), chrome, Vector3(0, 0, -0.25), X90)
	# three prongs
	for k in 3:
		var a := TAU * k / 3.0 + PI * 0.5
		var bx := BoxMesh.new()
		bx.size = Vector3(0.014, 0.012, 0.12)
		var prong := _part(bx, brass, Vector3(cos(a) * 0.07, sin(a) * 0.07, -0.29))
		prong.rotation = Vector3(-sin(a) * 0.35, cos(a) * 0.35, 0)
		var tip := SphereMesh.new()
		tip.radius = 0.009
		tip.height = 0.018
		_part(tip, glow, Vector3(cos(a) * 0.05, sin(a) * 0.05, -0.348))
	# core capsule on top
	var cap := CapsuleMesh.new()
	cap.radius = 0.022
	cap.height = 0.2
	_part(cap, glass, Vector3(0, 0.072, 0.0), X90)
	_part(cyl.call(0.026, 0.026, 0.02), brass, Vector3(0, 0.072, 0.1), X90)
	_part(cyl.call(0.026, 0.026, 0.02), brass, Vector3(0, 0.072, -0.1), X90)
	var inner := CapsuleMesh.new()
	inner.radius = 0.011
	inner.height = 0.17
	_part(inner, glow, Vector3(0, 0.072, 0.0), X90)
	# side vents
	for s: float in [-1.0, 1.0]:
		for k in 4:
			var v := BoxMesh.new()
			v.size = Vector3(0.004, 0.03, 0.012)
			_part(v, glow, Vector3(s * 0.066, 0.0, 0.08 - k * 0.03))
	# grip
	var grip := BoxMesh.new()
	grip.size = Vector3(0.04, 0.12, 0.06)
	_part(grip, graphite, Vector3(0, -0.09, 0.12), Vector3(0.25, 0, 0))

func _finish_ready() -> void:
	var model: Node3D = $Model
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0, -0.36)
	model.add_child(muzzle)
	_light = OmniLight3D.new()
	_light.light_color = _cur_color
	_light.light_energy = 0.0
	_light.omni_range = 2.5
	_light.position = Vector3(0, 0.05, -0.3)
	_light.light_cull_mask = 0xFFFFF
	add_child(_light)

func add_sway(rel: Vector2) -> void:
	_sway_target += rel * 0.00025

func on_fire(idx: int, res: Dictionary) -> void:
	_recoil = 1.0
	_pulse = 1.0
	_target_color = Game.COLOR_A if idx == 0 else Game.COLOR_B
	_cur_color = _target_color.lerp(Color.WHITE, 0.3)

func on_teleport() -> void:
	_sway_target += Vector2(0.0, 0.02)

func muzzle_position() -> Vector3:
	return muzzle.global_position

func _process(delta: float) -> void:
	if player == null:
		return
	_sway_target = _sway_target.lerp(Vector2.ZERO, 1.0 - exp(-delta * 6.0))
	_sway = _sway.lerp(_sway_target, 1.0 - exp(-delta * 12.0))
	_recoil = move_toward(_recoil, 0.0, delta * 5.0)
	_pulse = move_toward(_pulse, 0.0, delta * 2.5)
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	if player.is_on_floor():
		_bob_t += delta * hs * 1.9
	var bob := Vector3(sin(_bob_t) * 0.006, -absf(cos(_bob_t)) * 0.007, 0.0) * clampf(hs / 5.0, 0.0, 1.0)
	var fall := clampf(player.velocity.y * 0.002, -0.03, 0.03)
	var r := _recoil * _recoil
	position = base_pos + bob + Vector3(-_sway.x * 0.5, _sway.y * 0.5 - fall, r * 0.06)
	rotation = Vector3(r * 0.18 + _sway.y * 1.5, -_sway.x * 1.5, -_sway.x * 2.0)
	_cur_color = _cur_color.lerp(_target_color, 1.0 - exp(-delta * 3.0))
	var e := 6.0 + _pulse * 14.0 + sin(Time.get_ticks_msec() * 0.004) * 1.0
	for m in _glow_mats:
		m.set_shader_parameter("emission_color", Vector3(_cur_color.r, _cur_color.g, _cur_color.b))
	_glow_mats[0].set_shader_parameter("emission_energy", e)
	_glow_mats[1].set_shader_parameter("emission_energy", 0.8 + _pulse * 2.0)
	_light.light_color = _cur_color
	_light.light_energy = 0.12 + _pulse * 1.5
