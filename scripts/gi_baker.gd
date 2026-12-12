class_name GIBaker
extends RefCounted
## Bakes a VoxelGI volume for a chamber at load time.
## VoxelGI lives in the scenario, so the main camera and every rift view share the
## same global illumination (SDFGI is per viewport and would be paid per rift view).
## The voxelizer only understands BaseMaterial3D, so every shader material is swapped
## for a matching StandardMaterial3D proxy (albedo / emission) during the bake.

const ALBEDO := {
	0: Color(0.83, 0.82, 0.79),    # ceramic wall panel
	1: Color(0.60, 0.60, 0.585),   # ceramic floor panel
	2: Color(0.09, 0.095, 0.105),  # anodized graphite
	3: Color(0.07, 0.072, 0.078),  # terrazzo
	4: Color(0.045, 0.047, 0.052), # ceiling
	5: Color(0.04, 0.04, 0.045),   # glossy black trim
	6: Color(0.27, 0.265, 0.255),  # concrete
}

static var _proxies := {}

static func bake(builder: LevelBuilder, parent: Node3D, subdiv := VoxelGI.SUBDIV_256) -> VoxelGI:
	var t0 := Time.get_ticks_msec()
	var bounds := AABB()
	var first := true
	for bx: Dictionary in builder.boxes:
		var a: AABB = bx.aabb
		bounds = a if first else bounds.merge(a)
		first = false
	if first:
		return null
	bounds = bounds.grow(0.5)
	var swaps: Array = []
	_swap(builder.root, swaps)
	var gi := VoxelGI.new()
	gi.name = "VoxelGI"
	gi.subdiv = subdiv
	gi.size = bounds.size
	gi.position = bounds.get_center()
	parent.add_child(gi)
	gi.bake(builder.root, false)
	for s: Array in swaps:
		(s[0] as GeometryInstance3D).set("material_override", s[1])
	var d := gi.data
	if d:
		d.energy = float(builder.mood.get("gi_energy", 1.0))
		d.propagation = 0.62
		d.bias = 1.2
		d.normal_bias = 0.3
		d.dynamic_range = 4.0
		d.use_two_bounces = true
		d.interior = not bool(builder.mood.get("sky_gi", false))
	print("GI baked in ", Time.get_ticks_msec() - t0, " ms, size ", bounds.size)
	return gi

static func _swap(n: Node, swaps: Array) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.gi_mode == GeometryInstance3D.GI_MODE_STATIC and mi.material_override is ShaderMaterial:
			var p := _proxy(mi.material_override as ShaderMaterial)
			if p:
				swaps.append([mi, mi.material_override])
				mi.material_override = p
	for c in n.get_children():
		_swap(c, swaps)

static func _proxy(m: ShaderMaterial) -> StandardMaterial3D:
	if _proxies.has(m):
		return _proxies[m]
	var path := m.shader.resource_path if m.shader else ""
	var p := StandardMaterial3D.new()
	if path.ends_with("surface.gdshader"):
		var style := int(m.get_shader_parameter("style"))
		p.albedo_color = ALBEDO.get(style, Color(0.5, 0.5, 0.5))
	elif path.ends_with("emissive.gdshader"):
		var c: Vector3 = m.get_shader_parameter("color")
		var e := float(m.get_shader_parameter("energy"))
		p.albedo_color = Color(0, 0, 0)
		p.emission_enabled = true
		p.emission = Color(c.x, c.y, c.z)
		p.emission_energy_multiplier = e
	else:
		p = null
	_proxies[m] = p
	return p
