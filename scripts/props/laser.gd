class_name Laser
extends Node3D
## Wall-mounted thermal beam emitter. The beam follows rifts, is redirected by lens
## cubes, powers receivers and burns the player.

const COLOR := Color(1.0, 0.24, 0.1)
const MAX_PIECES := 16

var pm: PortalManager
var dir := Vector3.FORWARD
var pieces: Array[MeshInstance3D] = []
var glow_pieces: Array[MeshInstance3D] = []
var core_mat: ShaderMaterial
var glow_mat: ShaderMaterial
var hit_light: OmniLight3D
var hit_sparks: GPUParticles3D
var end_point := Vector3.ZERO
var last_segs: Array = []
var last_collider: Object
var _hum: AudioStreamPlayer3D

static func create(b: LevelBuilder, pos: Vector3, direction: Vector3, portal_manager: PortalManager) -> Laser:
	var l := Laser.new()
	l.pm = portal_manager
	l.dir = direction.normalized()
	b.props.add_child(l)
	l.global_transform = Transform3D(LevelBuilder._basis_from_normal(l.dir), pos)
	return l

func _ready() -> void:
	name = "Laser"
	# housing: square wall plate + barrel + glowing aperture ring
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.9, 0.9, 0.12)
	plate.mesh = pb
	plate.position = Vector3(0, 0, 0.04)
	plate.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
	add_child(plate)
	var barrel := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.26
	cm.height = 0.36
	cm.radial_segments = 32
	barrel.mesh = cm
	barrel.rotation = Vector3(PI * 0.5, 0, 0)
	barrel.position = Vector3(0, 0, 0.26)
	barrel.material_override = LevelBuilder.material(LevelBuilder.M_METAL)
	add_child(barrel)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.12
	tm.outer_radius = 0.16
	tm.rings = 32
	tm.ring_segments = 8
	ring.mesh = tm
	ring.rotation = Vector3(PI * 0.5, 0, 0)
	ring.position = Vector3(0, 0, 0.44)
	ring.material_override = LevelBuilder.emissive_material(COLOR, 7.0, 1)
	add_child(ring)
	var col := StaticBody3D.new()
	col.collision_layer = Game.L_WORLD
	col.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.9, 0.9, 0.5)
	cs.shape = sh
	cs.position = Vector3(0, 0, 0.2)
	col.add_child(cs)
	add_child(col)
	var al := OmniLight3D.new()
	al.light_color = COLOR
	al.light_energy = 1.2
	al.omni_range = 2.5
	al.position = Vector3(0, 0, 0.7)
	add_child(al)

	core_mat = FX._beam_mat(COLOR, 9.0)
	glow_mat = FX._beam_mat(COLOR, 1.6)
	for i in MAX_PIECES:
		pieces.append(FX.segment(self, Vector3.ZERO, Vector3.UP, 0.016, core_mat))
		glow_pieces.append(FX.segment(self, Vector3.ZERO, Vector3.UP, 0.06, glow_mat))
	for m in pieces + glow_pieces:
		m.top_level = true
		m.visible = false
	hit_light = OmniLight3D.new()
	hit_light.light_color = COLOR
	hit_light.light_energy = 2.2
	hit_light.omni_range = 2.8
	hit_light.top_level = true
	add_child(hit_light)
	hit_sparks = _make_sparks()
	hit_sparks.top_level = true
	add_child(hit_sparks)
	_hum = AudioStreamPlayer3D.new()
	_hum.bus = "SFX"
	_hum.stream = Sfx.stream("laser_hit")
	_hum.volume_db = -16.0
	_hum.unit_size = 3.0
	_hum.top_level = true
	add_child(_hum)

func _make_sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.5
	p.local_coords = false
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0, 1, 0)
	pmat.spread = 70.0
	pmat.initial_velocity_min = 1.0
	pmat.initial_velocity_max = 3.5
	pmat.gravity = Vector3(0, -9.0, 0)
	pmat.scale_min = 0.5
	pmat.scale_max = 1.2
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pmat.color_ramp = gt
	p.process_material = pmat
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/spark.gdshader")
	sm.set_shader_parameter("color", Vector3(1.0, 0.55, 0.2))
	sm.set_shader_parameter("energy", 9.0)
	q.material = sm
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

## Trace the beam; returns [[a, b], ...] and notifies whatever it ends on.
func _physics_process(delta: float) -> void:
	var o := global_position + dir * 0.45
	var d := dir
	var segs: Array = []
	var exclude: Array = []
	var end_n := -d
	var lit_lens := {}
	for bounce in 5:
		var r := pm.trace(o, d, 120.0, Game.L_WORLD | Game.L_PROPS | Game.L_PLAYER, exclude, 6)
		for s: Array in r.segments:
			segs.append([s[0], s[1]])
		end_point = r.position
		end_n = r.normal
		last_collider = r.collider
		if not r.hit:
			break
		var c: Object = r.collider
		if c is Player:
			(c as Player).laser_damage(delta)
			break
		if c is Cube and (c as Cube).lens and not lit_lens.has(c):
			var cube := c as Cube
			lit_lens[c] = true
			cube.lit = true
			# re-emit from the lens centre along its facing
			var last: Array = segs[segs.size() - 1]
			last[1] = cube.global_position
			o = cube.global_position
			d = cube.beam_dir()
			exclude = [cube.get_rid()]
			o += d * (Cube.SIZE * 0.5 + 0.02)
			segs.append([cube.global_position, o])
			continue
		if c is Node and (c as Node).has_meta("receiver"):
			var rc: Node = (c as Node).get_meta("receiver")
			if rc.has_method("beam_hit"):
				rc.beam_hit()
		break
	last_segs = segs
	for i in MAX_PIECES:
		var show := i < segs.size()
		pieces[i].visible = show
		glow_pieces[i].visible = show
		if show:
			FX.place_segment(pieces[i], segs[i][0], segs[i][1])
			FX.place_segment(glow_pieces[i], segs[i][0], segs[i][1])
	hit_light.global_position = end_point + end_n * 0.15
	hit_sparks.global_position = end_point
	hit_sparks.emitting = true
	_hum.global_position = end_point
	if not _hum.playing and is_inside_tree():
		_hum.play()
