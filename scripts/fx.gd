class_name FX
extends RefCounted
## One-shot visual effects.

static var _beam_shader: Shader
static var _spark_shader: Shader

static func _beam_mat(color: Color, energy: float) -> ShaderMaterial:
	if _beam_shader == null:
		_beam_shader = load("res://shaders/beam.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _beam_shader
	m.set_shader_parameter("color", Vector3(color.r, color.g, color.b))
	m.set_shader_parameter("energy", energy)
	return m

## Cylinder mesh between two points (Y axis aligned to the segment).
static func segment(parent: Node, a: Vector3, b: Vector3, radius: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 1.0
	cm.radial_segments = 10
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(mi)
	place_segment(mi, a, b)
	return mi

static func place_segment(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.001:
		mi.visible = false
		return
	mi.visible = true
	var y := d / len
	var x := y.cross(Vector3.UP) if absf(y.y) < 0.99 else y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	mi.global_transform = Transform3D(Basis(x, y * len, z), (a + b) * 0.5)

static func tracer(parent: Node, segments: Array, color: Color, start: Vector3) -> void:
	var m := _beam_mat(color, 6.0)
	var nodes: Array = []
	for i in segments.size():
		var s: Array = segments[i]
		var a: Vector3 = start if i == 0 else s[0]
		var b: Vector3 = s[1]
		nodes.append(segment(parent, a, b, 0.012, m))
	var tw := parent.create_tween()
	tw.tween_method(func(v: float) -> void: m.set_shader_parameter("fade", v), 1.0, 0.0, 0.16)
	tw.tween_callback(func() -> void:
		for n in nodes:
			if is_instance_valid(n):
				n.queue_free())

static func sparks(parent: Node, pos: Vector3, normal: Vector3, color: Color, amount := 40, speed := 3.0) -> void:
	if _spark_shader == null:
		_spark_shader = load("res://shaders/spark.gdshader")
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.6
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 70.0
	pm.initial_velocity_min = speed * 0.3
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -6, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.04, 0.04)
	var sm := ShaderMaterial.new()
	sm.shader = _spark_shader
	sm.set_shader_parameter("color", Vector3(color.r, color.g, color.b))
	sm.set_shader_parameter("energy", 8.0)
	q.material = sm
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	var n := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var up := Vector3.UP if absf(n.y) < 0.99 else Vector3.FORWARD
	var x := up.cross(n).normalized()
	p.global_transform = Transform3D(Basis(x, n.cross(x), n), pos + n * 0.02)
	p.emitting = true
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = 2.5
	l.omni_range = 2.5
	parent.add_child(l)
	l.global_position = pos + n * 0.15
	var tw := parent.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.25)
	tw.tween_interval(0.6)
	tw.tween_callback(func() -> void:
		p.queue_free()
		l.queue_free())
