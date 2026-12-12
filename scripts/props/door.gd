class_name Door
extends Node3D
## Sliding double door. Opens automatically when the player approaches (no
## requirements) or when every required logic id is active.

var requires: Array = []
var logic: Dictionary
var panels: Array = []
var closed_pos: Array = []
var open_pos: Array = []
var open_t := 0.0
var is_open := false
var status_mat: ShaderMaterial
var lateral := Vector3.RIGHT

static func create(b: LevelBuilder, center: Vector3, f: Vector3, req: Array = [], width := 2.0, height := 3.0) -> Door:
	var d := Door.new()
	d.requires = req
	d.logic = b.logic
	d.position = center
	b.props.add_child(d)
	d._build(f, width, height)
	b.doors.append(d)
	return d

func _build(f: Vector3, width: float, height: float) -> void:
	var r := Vector3.UP.cross(f).normalized()
	lateral = r
	var basis := Basis(r, Vector3.UP, f)
	status_mat = ShaderMaterial.new()
	status_mat.shader = load("res://shaders/emissive.gdshader")
	status_mat.set_shader_parameter("pattern", 1)
	status_mat.set_shader_parameter("energy", 5.0)
	_set_status(false)
	var half := width * 0.5
	for side: float in [-1.0, 1.0]:
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		body.collision_layer = Game.L_WORLD
		body.collision_mask = 0
		var cpos := r * side * half * 0.5 + Vector3.UP * height * 0.5
		body.position = cpos
		body.basis = basis
		add_child(body)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(half, height, 0.22)
		cs.shape = sh
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(half - 0.01, height - 0.01, 0.2)
		mi.mesh = bm
		mi.material_override = LevelBuilder.material(LevelBuilder.M_METAL)
		body.add_child(mi)
		# glowing seam strip at the meeting edge, on both faces
		for face: float in [-1.0, 1.0]:
			var s := MeshInstance3D.new()
			var sb := BoxMesh.new()
			sb.size = Vector3(0.05, height * 0.8, 0.01)
			s.mesh = sb
			s.material_override = status_mat
			s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			s.position = Vector3(-side * (half * 0.5 - 0.06), 0, face * 0.105)
			body.add_child(s)
		panels.append(body)
		closed_pos.append(cpos)
		open_pos.append(cpos + r * side * (half + 0.05))
	# frame trims on both faces
	for face: float in [-1.0, 1.0]:
		var fr := [
			[Vector3(-half - 0.12, 0, 0), Vector3(-half, height + 0.12, 0)],
			[Vector3(half, 0, 0), Vector3(half + 0.12, height + 0.12, 0)],
			[Vector3(-half - 0.12, height, 0), Vector3(half + 0.12, height + 0.12, 0)],
		]
		for p in fr:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var a: Vector3 = p[0]
			var c: Vector3 = p[1]
			bm.size = Vector3(c.x - a.x, c.y - a.y, 0.06)
			mi.mesh = bm
			mi.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
			var lp := Vector3((a.x + c.x) * 0.5, (a.y + c.y) * 0.5, 0)
			mi.transform = Transform3D(basis, basis * lp + f * face * 0.52)
			add_child(mi)
		var lamp := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(width * 0.6, 0.05, 0.02)
		lamp.mesh = lb
		lamp.material_override = status_mat
		lamp.transform = Transform3D(basis, Vector3.UP * (height + 0.06) + f * face * 0.56)
		add_child(lamp)

func _set_status(open: bool) -> void:
	var c := Color(0.35, 1.0, 0.75) if open else Color(1.0, 0.16, 0.12)
	status_mat.set_shader_parameter("color", Vector3(c.r, c.g, c.b))

func _should_open() -> bool:
	if requires.is_empty():
		var p := get_tree().get_first_node_in_group("player") as Node3D
		return p != null and p.global_position.distance_to(global_position) < 4.5
	for id in requires:
		var n = logic.get(id)
		if n == null or not n.active:
			return false
	return true

func _physics_process(delta: float) -> void:
	var want := _should_open()
	if want != is_open:
		is_open = want
		_set_status(is_open)
		if has_node("/root/Sfx"):
			Sfx.play3d("door", global_position + Vector3.UP * 1.5)
	open_t = move_toward(open_t, 1.0 if is_open else 0.0, delta * 1.8)
	var e := open_t * open_t * (3.0 - 2.0 * open_t)
	for i in panels.size():
		var p: AnimatableBody3D = panels[i]
		p.position = (closed_pos[i] as Vector3).lerp(open_pos[i], e)
