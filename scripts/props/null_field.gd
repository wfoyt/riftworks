class_name NullField
extends Node3D
## A sheet of energy spanning an opening. Players passing through lose their rifts;
## cubes passing through are dissolved (and respawn at their dispenser).

var pm: PortalManager
var mat: ShaderMaterial
var _pulse := 0.0

## mn/mx: the opening (one axis should be thin, it becomes the sheet's normal).
static func create(b: LevelBuilder, mn: Vector3, mx: Vector3, portal_manager: PortalManager) -> NullField:
	var f := NullField.new()
	f.pm = portal_manager
	b.props.add_child(f)
	f._build(mn, mx)
	b.fields.append(f)
	return f

func _build(mn: Vector3, mx: Vector3) -> void:
	name = "NullField"
	var size := mx - mn
	var thin := 0
	for ax in 3:
		if size[ax] < size[thin]:
			thin = ax
	var c := (mn + mx) * 0.5
	position = c
	# sheet
	var u_ax := 0 if thin != 0 else 2
	var w := size[u_ax]
	var h := size.y
	var sheet := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	sheet.mesh = qm
	if thin == 0:
		sheet.rotation = Vector3(0, PI * 0.5, 0)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/null_field.gdshader")
	mat.set_shader_parameter("size", Vector2(w, h))
	sheet.material_override = mat
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(sheet)
	# emitter rails on both sides
	var along := Vector3.ZERO
	along[u_ax] = 1.0
	for side: float in [-1.0, 1.0]:
		var rail := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var rs := Vector3(0.22, h, 0.22)
		bm.size = rs
		rail.mesh = bm
		rail.position = along * side * (w * 0.5 + 0.06)
		rail.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
		add_child(rail)
		var glow := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(0.05, h - 0.1, 0.05)
		glow.mesh = gm
		glow.position = along * side * (w * 0.5 - 0.03)
		glow.material_override = LevelBuilder.emissive_material(Color(0.6, 0.75, 1.0), 9.0, 1)
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(glow)
	var l := OmniLight3D.new()
	l.light_color = Color(0.55, 0.7, 1.0)
	l.light_energy = 0.8
	l.omni_range = maxf(w, h) * 0.6
	l.light_volumetric_fog_energy = 0.5
	add_child(l)
	# trigger volume
	var a := Area3D.new()
	a.collision_layer = Game.L_FIELD
	a.collision_mask = Game.L_PLAYER | Game.L_PROPS
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var tsz := size
	tsz[thin] = maxf(size[thin], 0.3)
	sh.size = tsz
	cs.shape = sh
	a.add_child(cs)
	add_child(a)
	a.body_entered.connect(_on_body)

func _on_body(body: Node3D) -> void:
	if body is Player:
		if pm.portals[0].placed or pm.portals[1].placed:
			pm.clear_portals()
			_pulse = 1.0
			Sfx.play3d("fizzle", body.global_position, -2.0)
	elif body is Cube:
		(body as Cube).dissolve()
		_pulse = 1.0

func _process(delta: float) -> void:
	_pulse = maxf(0.0, _pulse - delta * 2.5)
	mat.set_shader_parameter("pulse", _pulse)
