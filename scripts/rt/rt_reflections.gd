class_name RTReflections
extends CompositorEffect
## Hardware ray traced reflections for the main camera.
##
## The chamber is made of axis-aligned boxes, so the whole scene is one unit-cube BLAS
## instanced once per box (static geometry, glowing fixtures, doors, platforms, cubes
## and the rifts themselves). The TLAS is rebuilt whenever something moves.
##
## POST_SKY (`depth_grab`): keep the opaque-only depth (glass writes depth later).
## POST_TRANSPARENT (this effect), after the MSAA resolve:
##   1. trace: one reflection ray per glossy pixel via ray queries, temporally
##      accumulated. Hits visible on screen reuse the lit frame (so lasers, particles
##      and rift views show up too); others are shaded from material/light tables
##      with traced shadows.
##   2. composite: edge-aware glossy filter added to the frame.
## (MSAA targets are transient in Godot 4.8 and cannot be sampled, hence the split.)

const TRACE_SHADER := "res://shaders/rt/rt_trace.glsl"
const COMPOSITE_SHADER := "res://shaders/rt/rt_composite.glsl"
const DEPTH_SHADER := "res://shaders/rt/rt_depth.glsl"
const TEMPORAL_SHADER := "res://shaders/rt/rt_temporal.glsl"
const CTX := "rt_refl"
const UBO_SIZE := 592

const CUBE_ALBEDO := Color(0.78, 0.77, 0.74)
const LENS_ALBEDO := Color(0.55, 0.56, 0.6)
const DEFAULT_ALBEDO := Color(0.3, 0.3, 0.3)
const LIT_FIXTURE_REFL := 0.45

var strength := 1.0
var max_roughness := 0.62
var light_scale := 1.0
var blur_radius := 12.0
var debug := 0
var debug_alpha := 0.0
var flip_y := false
var depth_grab: RTDepthGrab

# ---- scene description (filled on the main thread)
var _static_xf: Array[Transform3D] = []
var _static_mat: PackedInt32Array = PackedInt32Array()
var _dyn: Array = []                 # [{node, local: Transform3D, mat}]
var _pm: PortalManager
var _rift_mat := [-1, -1]
var _rift_state := [Transform3D(), Transform3D(), Plane(), Plane(), false]   # updated in sync()
var _mats := PackedFloat32Array()
var _mat_keys := {}
var _lights := PackedFloat32Array()
var _light_count := 0
var _sun_dir := Vector3.DOWN
var _sun_color := Vector3.ZERO
var _sun_on := false
var _ambient := Vector3(0.03, 0.03, 0.035)
var _builder: LevelBuilder

var _mutex := Mutex.new()
var _dyn_state: Array = []           # [[Transform3D, visible: bool], ...] latest from sync()
var _dyn_dirty := true

# ---- render resources (render thread)
var rd: RenderingDevice
var _initialized := false
var _failed := false
var _trace_shader := RID()
var _trace_pipeline := RID()
var _depth_shader := RID()
var _depth_pipeline := RID()
var _temporal_shader := RID()
var _temporal_pipeline := RID()
var _comp_shader := RID()
var _comp_pipeline := RID()
var _vbuf := RID()
var _ibuf := RID()
var _blas := RID()
var _tlas := RID()
var _mat_buf := RID()
var _light_buf := RID()
var _ubo := RID()
var _lin := RID()
var _near := RID()
var _rt_shader := RID()
var _rt_pipeline := RID()
var _hit_sbt := RID()
var _sbt_range := 0
var _instances: Array[RDAccelerationStructureInstance] = []
var _static_count := 0
var _built := false
var _parity := 0
var _grabbed := false
var _frame := 0
var _prev_vp := Projection()
var _hist_ok := false
var _mean_s := 0.0
var _mean_d := 0.0
var _mean_a := 0.0

static func supported() -> bool:
	var dev := RenderingServer.get_rendering_device()
	if dev == null:
		return false
	if dev.has_method("has_feature"):
		return dev.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY)
	return false

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_normal_roughness = true
	access_resolved_color = true
	access_resolved_depth = true
	depth_grab = RTDepthGrab.new()
	depth_grab.fx = weakref(self)

func set_active(on: bool) -> void:
	enabled = on
	depth_grab.enabled = on

# ------------------------------------------------------------------ scene

## refl_scale: how strongly a reflection of this surface is added. Light fixtures that
## also have a real light already get Godot's analytic specular highlight, so their
## traced reflection is toned down to avoid doubling.
func _mat(albedo: Color, emission: Color, refl_scale := 1.0) -> int:
	var key := "%s|%s|%s" % [albedo.to_html(), str(emission), refl_scale]
	if _mat_keys.has(key):
		return _mat_keys[key]
	var i := _mats.size() / 8
	_mats.append_array([albedo.r, albedo.g, albedo.b, 1.0, emission.r, emission.g, emission.b, refl_scale])
	_mat_keys[key] = i
	return i

static func _box_xf(a: AABB) -> Transform3D:
	return Transform3D(Basis.from_scale(a.size.max(Vector3.ONE * 0.002)), a.get_center())

func _material_of(m: Material) -> int:
	if m is ShaderMaterial:
		var sm := m as ShaderMaterial
		if sm.shader == null:
			return -1
		var path := sm.shader.resource_path
		if path.ends_with("surface.gdshader"):
			var style := int(sm.get_shader_parameter("style"))
			return _mat(GIBaker.ALBEDO.get(style, DEFAULT_ALBEDO), Color.BLACK)
		if path.ends_with("emissive.gdshader"):
			var c: Vector3 = sm.get_shader_parameter("color")
			var e := float(sm.get_shader_parameter("energy"))
			var lin := Color(c.x, c.y, c.z).srgb_to_linear()
			return _mat(Color.BLACK, lin * e)
	return -1

func setup_scene(b: LevelBuilder, pm: PortalManager = null) -> void:
	_builder = b
	_static_xf.clear()
	_static_mat.clear()
	for bx in b.boxes:
		var m: int = bx.mat
		if m == LevelBuilder.M_GLASS:
			continue
		_static_xf.append(_box_xf(bx.aabb))
		_static_mat.append(_mat(GIBaker.ALBEDO.get(LevelBuilder.STYLE.get(m, 2), DEFAULT_ALBEDO), Color.BLACK))
	# decor meshes added straight to the geometry node (light housings, trims)
	_collect_decor(b.geo)
	for e in b.emitters:
		var col: Color = e.color
		_static_xf.append(_box_xf(e.aabb))
		_static_mat.append(_mat(Color.BLACK, col * float(e.energy), LIT_FIXTURE_REFL if e.get("lit", false) else 1.0))
	# dynamic props: box meshes with chamber materials + cubes
	_dyn.clear()
	var cube_nodes := {}
	for c in b.cubes:
		if is_instance_valid(c):
			cube_nodes[c] = true
			var lens: bool = c.get("lens") == true
			var mi := _mat(LENS_ALBEDO if lens else CUBE_ALBEDO, Color.BLACK)
			_dyn.append({"node": c, "local": Transform3D(Basis.from_scale(Vector3.ONE * Cube.SIZE), Vector3.ZERO), "mat": mi})
	_collect_props(b.props, cube_nodes)
	_pm = pm
	if pm:
		for p in pm.portals:
			var col: Color = p.color.srgb_to_linear()
			var mi := _mat(Color.BLACK, col * 1.6)
			_rift_mat[p.index] = mi
			_dyn.append({"node": p, "local": Transform3D(Basis.from_scale(Vector3(Portal.VW * 2.0, Portal.VH * 2.0, 0.02)), Vector3(0, 0, 0.012)), "mat": mi, "rift": true})
	if OS.get_cmdline_user_args().has("--rtdebug=9"):
		for d in _dyn:
			var mi: int = d.mat
			if _mats[mi * 8 + 4] + _mats[mi * 8 + 5] + _mats[mi * 8 + 6] > 0.0:
				print("RTCAL dyn emissive mat %d  %s" % [mi, (d.node as Node).get_path()])
	# lights
	_lights.clear()
	_light_count = 0
	for l in b.area_lights:
		var c: Vector3 = l.center
		var u: Vector3 = l.u
		var v: Vector3 = l.v
		var n: Vector3 = l.n
		var col: Color = l.color
		_lights.append_array([c.x, c.y, c.z, float(l.energy), u.x, u.y, u.z, n.x, v.x, v.y, v.z, n.y, col.r, col.g, col.b, n.z,
			float(l.get("range", 20.0)), float(l.get("att", 2.0)), 0.0, 0.0])
		_light_count += 1
	if _light_count == 0:
		_lights.resize(20)
	if is_instance_valid(b.sun_light):
		var s := b.sun_light
		_sun_on = true
		_sun_dir = (-s.global_transform.basis.z).normalized()
		var sc := s.light_color.srgb_to_linear() * s.light_energy
		_sun_color = Vector3(sc.r, sc.g, sc.b)
	var amb := float(b.mood.get("ambient", 0.15)) * float(b.mood.get("gi_energy", 1.0))
	# calibrated against the lit frame (GI bounce + Godot's ambient specular)
	_ambient = Vector3(2.0, 2.03, 2.15) * amb
	sync()

func _collect_decor(n: Node) -> void:
	for ch in n.get_children():
		if ch is StaticBody3D and ch.has_meta("box_index"):
			continue    # registered box, already in the static list
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is BoxMesh:
			var mi := ch as MeshInstance3D
			var mat := mi.material_override
			if mat is ShaderMaterial and (mat as ShaderMaterial).shader and (mat as ShaderMaterial).shader.resource_path.ends_with("surface.gdshader"):
				var s: Vector3 = (mi.mesh as BoxMesh).size
				_static_xf.append(mi.global_transform * Transform3D(Basis.from_scale(s), Vector3.ZERO))
				_static_mat.append(_material_of(mat))
		if ch is Node3D:
			_collect_decor(ch)

func _collect_props(n: Node, skip: Dictionary) -> void:
	for ch in n.get_children():
		if skip.has(ch):
			continue
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is BoxMesh:
			var mi := ch as MeshInstance3D
			var m := _material_of(mi.material_override)
			if m >= 0:
				var s: Vector3 = (mi.mesh as BoxMesh).size
				_dyn.append({"node": mi, "local": Transform3D(Basis.from_scale(s), Vector3.ZERO), "mat": m})
		_collect_props(ch, skip)

## Main thread: capture the transforms of everything that can move.
func sync() -> void:
	var st: Array = []
	st.resize(_dyn.size())
	for i in _dyn.size():
		var d: Dictionary = _dyn[i]
		var node: Node3D = d.node
		if not is_instance_valid(node) or not node.is_inside_tree():
			st[i] = [Transform3D(), false]
			continue
		var vis := node.is_visible_in_tree()
		if d.get("rift", false):
			vis = node.placed
		st[i] = [node.global_transform * d.local, vis]
	var rs := [Transform3D(), Transform3D(), Plane(), Plane(), false]
	if is_instance_valid(_pm) and _pm.portals.size() == 2 and _pm.is_linked():
		for i in 2:
			rs[i] = _pm.transfer(i)
			var exit_xf: Transform3D = _pm.portals[1 - i].global_transform
			var n := exit_xf.basis.z.normalized()
			rs[2 + i] = Plane(n, n.dot(exit_xf.origin))
		rs[4] = true
	_mutex.lock()
	_rift_state = rs
	if st != _dyn_state:
		_dyn_state = st
		_dyn_dirty = true
	_mutex.unlock()

# ------------------------------------------------------------------ render

func _init_rd() -> bool:
	if _initialized:
		return true
	if _failed:
		return false
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		_failed = true
		return false
	_trace_shader = _load_shader(TRACE_SHADER)
	_comp_shader = _load_shader(COMPOSITE_SHADER)
	_depth_shader = _load_shader(DEPTH_SHADER)
	_temporal_shader = _load_shader(TEMPORAL_SHADER)
	if not _trace_shader.is_valid() or not _comp_shader.is_valid() or not _depth_shader.is_valid() or not _temporal_shader.is_valid():
		_failed = true
		return false
	_trace_pipeline = rd.compute_pipeline_create(_trace_shader)
	_depth_pipeline = rd.compute_pipeline_create(_depth_shader)
	_temporal_pipeline = rd.compute_pipeline_create(_temporal_shader)
	_comp_pipeline = rd.compute_pipeline_create(_comp_shader)
	# unit cube
	var verts := PackedFloat32Array()
	for i in 8:
		verts.append_array([0.5 if i & 1 else -0.5, 0.5 if i & 2 else -0.5, 0.5 if i & 4 else -0.5])
	# faces in FACE_N order: +X -X +Y -Y +Z -Z
	var faces := [[1, 3, 7, 5], [0, 4, 6, 2], [2, 6, 7, 3], [0, 1, 5, 4], [4, 5, 7, 6], [0, 2, 3, 1]]
	var idx := PackedInt32Array()
	for f in faces:
		idx.append_array([f[0], f[1], f[2], f[0], f[2], f[3]])
	var bits := RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT | RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT
	var vb := verts.to_byte_array()
	_vbuf = rd.vertex_buffer_create(vb.size(), vb, bits)
	var ib := idx.to_byte_array()
	_ibuf = rd.index_buffer_create(idx.size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, ib, false, bits)
	var g := RDAccelerationStructureGeometry.new()
	g.vertex_buffer = _vbuf
	g.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	g.vertex_stride = 12
	g.vertex_count = 8
	g.index_buffer = _ibuf
	g.index_count = idx.size()
	g.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	_blas = rd.blas_create([g], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	if not _blas.is_valid():
		push_warning("RT: BLAS creation failed")
		_failed = true
		return false
	rd.blas_build(_blas)
	if not _make_sbt():
		_failed = true
		return false
	_static_count = _static_xf.size()
	var total := _static_count + _dyn.size()
	_tlas = rd.tlas_create(maxi(total, 1), RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	if not _tlas.is_valid():
		push_warning("RT: TLAS creation failed")
		_failed = true
		return false
	_instances.clear()
	for i in _static_count:
		_instances.append(_make_instance(_static_xf[i], _static_mat[i], true))
	for d in _dyn:
		_instances.append(_make_instance(Transform3D(), d.mat, false))
	var mb := _mats.to_byte_array()
	_mat_buf = rd.storage_buffer_create(mb.size(), mb)
	var lb := _lights.to_byte_array()
	_light_buf = rd.storage_buffer_create(lb.size(), lb)
	_ubo = rd.uniform_buffer_create(UBO_SIZE)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_lin = rd.sampler_create(ss)
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_near = rd.sampler_create(ss)
	_initialized = true
	print("RT: ray traced reflections ready (%d static + %d dynamic instances, %d materials, %d area lights)" % [_static_count, _dyn.size(), _mats.size() / 8, _light_count])
	return true

func _make_instance(xf: Transform3D, mat: int, vis: bool) -> RDAccelerationStructureInstance:
	var inst := RDAccelerationStructureInstance.new()
	inst.blas = _blas
	inst.transform = xf
	inst.id = mat
	inst.mask = 0xFF if vis else 0
	inst.hit_sbt_range = _sbt_range
	inst.flags = RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_FORCE_OPAQUE_BIT | RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT
	return inst

## Godot requires every TLAS instance to reference a hit shader binding table range,
## even when the scene is only traced with ray queries. A trivial pipeline provides it.
func _make_sbt() -> bool:
	var stage := "#version 460\n#extension GL_EXT_ray_tracing : require\nlayout(location = 0) %s vec4 payload;\nvoid main() { payload = vec4(0.0); }\n"
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_raygen = stage % "rayPayloadEXT"
	src.source_miss = stage % "rayPayloadInEXT"
	src.source_closest_hit = stage % "rayPayloadInEXT"
	var spirv := rd.shader_compile_spirv_from_source(src)
	var err := spirv.compile_error_raygen + spirv.compile_error_miss + spirv.compile_error_closest_hit
	if err != "":
		push_warning("RT: SBT shader compile error: " + err)
		return false
	_rt_shader = rd.shader_create_from_spirv(spirv, "rt_sbt")
	if not _rt_shader.is_valid():
		push_warning("RT: SBT shader creation failed")
		return false
	var ps := RDPipelineShader.new()
	ps.shader = _rt_shader
	var hg := RDHitGroup.new()
	hg.closest_hit_shader = ps
	_rt_pipeline = rd.raytracing_pipeline_create([ps], [ps], [hg], 1)
	if not _rt_pipeline.is_valid():
		push_warning("RT: raytracing pipeline creation failed")
		return false
	_hit_sbt = rd.hit_sbt_create(_rt_pipeline, 1)
	_sbt_range = rd.hit_sbt_range_alloc(_hit_sbt, 1)
	rd.hit_sbt_range_update(_hit_sbt, _sbt_range, 0, PackedInt32Array([0]))
	return _sbt_range != 0

func _load_shader(path: String, version := "") -> RID:
	var f: RDShaderFile = load(path)
	if f == null:
		push_warning("RT: cannot load " + path)
		return RID()
	var spirv := f.get_spirv(version)
	if spirv == null or spirv.compile_error_compute != "":
		push_warning("RT: shader compile error in %s: %s" % [path, spirv.compile_error_compute if spirv else "?"])
		return RID()
	var s := rd.shader_create_from_spirv(spirv)
	if not s.is_valid():
		push_warning("RT: shader creation failed for " + path)
	return s

func _update_tlas() -> void:
	_mutex.lock()
	var dirty := _dyn_dirty or not _built
	var st := _dyn_state
	_dyn_dirty = false
	_mutex.unlock()
	if not dirty:
		return
	for i in mini(st.size(), _dyn.size()):
		var inst := _instances[_static_count + i]
		inst.transform = st[i][0]
		inst.mask = 0xFF if st[i][1] else 0
	rd.tlas_build(_tlas, _instances)
	_built = true

static func _put_proj(a: PackedFloat32Array, p: Projection) -> void:
	for c in [p.x, p.y, p.z, p.w]:
		a.append_array([c.x, c.y, c.z, c.w])

static func _put_xf(a: PackedFloat32Array, t: Transform3D) -> void:
	var b := t.basis
	a.append_array([b.x.x, b.x.y, b.x.z, 0.0, b.y.x, b.y.y, b.y.z, 0.0, b.z.x, b.z.y, b.z.z, 0.0, t.origin.x, t.origin.y, t.origin.z, 1.0])

## POST_SKY: start of the frame for this effect; keep the opaque depth.
func grab_depth(render_data: RenderData) -> void:
	if not _init_rd():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	_ensure_textures(buffers, size)
	_parity = 1 - _parity
	var uniforms := [
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_near, buffers.get_depth_layer(0)]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [buffers.get_texture(CTX, "td%d" % _parity)]),
	]
	var set := UniformSetCacheRD.get_cache(_depth_shader, 0, uniforms)
	var pc := PackedFloat32Array([float(size.x), float(size.y), 0.0, 0.0]).to_byte_array()
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, _depth_pipeline)
	rd.compute_list_bind_uniform_set(cl, set, 0)
	rd.compute_list_set_push_constant(cl, pc, pc.size())
	rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()
	_grabbed = true

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or not _initialized or not _grabbed:
		return
	_grabbed = false
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var sdata := render_data.get_render_scene_data()
	if buffers == null or sdata == null:
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0 or not buffers.has_texture(CTX, "acc0"):
		return
	var f := buffers.get_texture_format(CTX, "acc0")
	if f.width != size.x or f.height != size.y:
		return
	_update_tlas()

	var cam := sdata.get_cam_transform()
	# already the device projection (y flipped, reversed z)
	var proj := sdata.get_cam_projection()
	var p := PackedFloat32Array()
	_put_proj(p, proj.inverse())
	_put_xf(p, cam)
	_put_xf(p, cam.affine_inverse())
	_put_proj(p, proj)
	p.append_array([cam.origin.x, cam.origin.y, cam.origin.z, float(_frame % 64)])
	p.append_array([_sun_dir.x, _sun_dir.y, _sun_dir.z, 1.0 if _sun_on else 0.0])
	p.append_array([_sun_color.x, _sun_color.y, _sun_color.z, 0.0])
	p.append_array([_ambient.x, _ambient.y, _ambient.z, 0.0])
	p.append_array([float(size.x), float(size.y), float(_light_count), max_roughness])
	p.append_array([strength, 1.0 if flip_y else 0.0, float(debug), light_scale])
	_put_proj(p, _prev_vp if _hist_ok else Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO))
	_mutex.lock()
	var rs: Array = _rift_state
	_mutex.unlock()
	_put_xf(p, rs[0])
	_put_xf(p, rs[1])
	for i in 2:
		var pl: Plane = rs[2 + i]
		p.append_array([pl.normal.x, pl.normal.y, pl.normal.z, pl.d])
	p.append_array([float(_rift_mat[0]), float(_rift_mat[1]), 1.0 if rs[4] else 0.0, debug_alpha])
	_prev_vp = proj * Projection(cam.affine_inverse())
	_hist_ok = true
	_frame += 1
	var pb := p.to_byte_array()
	rd.buffer_update(_ubo, 0, pb.size(), pb)

	var color := buffers.get_color_layer(0)
	var nr := buffers.get_texture_slice("forward_clustered", "normal_roughness", 0, 0, 1, 1)
	var raw := buffers.get_texture(CTX, "raw")
	var mv := buffers.get_texture(CTX, "mv")
	var tdepth := buffers.get_texture(CTX, "td%d" % _parity)
	var hdepth := buffers.get_texture(CTX, "td%d" % (1 - _parity))
	var uniforms := [
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_lin, color]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_near, tdepth]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_near, nr]),
		_u(RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE, 3, [_tlas]),
		_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 4, [_mat_buf]),
		_u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 5, [_light_buf]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 6, [raw]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 7, [mv]),
		_u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 8, [_ubo]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 10, [_near, hdepth]),
	]
	var set := UniformSetCacheRD.get_cache(_trace_shader, 0, uniforms)
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, _trace_pipeline)
	rd.compute_list_bind_uniform_set(cl, set, 0)
	rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()
	if debug == 9 and _frame == 80:
		_calibration_report(raw, size)
	# temporal accumulation
	var tu := [
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_near, raw]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_near, mv]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_lin, buffers.get_texture(CTX, "acc%d" % (1 - _parity))]),
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 3, [buffers.get_texture(CTX, "acc%d" % _parity)]),
	]
	var tset := UniformSetCacheRD.get_cache(_temporal_shader, 0, tu)
	var tpc := PackedFloat32Array([float(size.x), float(size.y), 0.0, 0.0]).to_byte_array()
	cl = rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, _temporal_pipeline)
	rd.compute_list_bind_uniform_set(cl, tset, 0)
	rd.compute_list_set_push_constant(cl, tpc, tpc.size())
	rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()
	_composite(buffers, size)

## Debug: compare analytic shading against the lit frame for hits visible on screen.
func _calibration_report(tex: RID, size: Vector2i) -> void:
	var data := rd.texture_get_data(tex, 0)
	if data.size() < size.x * size.y * 8:
		return
	var by_mat := {}
	for y in range(0, size.y, 6):
		for x in range(0, size.x, 6):
			var o := (y * size.x + x) * 8
			if data.decode_half(o + 6) < 0.5:
				continue
			var sl := data.decode_half(o)
			var al := data.decode_half(o + 2)
			var m := int(round(data.decode_half(o + 4)))
			if sl < 0.003:
				continue
			if not by_mat.has(m):
				by_mat[m] = []
			by_mat[m].append([sl, al])
	# least squares: screen = k1 * direct + k2 * (albedo * ambient) over diffuse materials
	var sdd := 0.0
	var sda := 0.0
	var saa := 0.0
	var ssd := 0.0
	var ssa := 0.0
	var cnt := 0
	for m in by_mat:
		var a := _mats.slice(m * 8, m * 8 + 8)
		var alum: float = a[0] * 0.2126 + a[1] * 0.7152 + a[2] * 0.0722
		var elum: float = a[4] + a[5] + a[6]
		var r: Array = by_mat[m]
		var ratios := []
		for pr in r:
			ratios.append(pr[1] / maxf(pr[0], 1e-4))
		ratios.sort()
		print("RTCAL mat %d albedo %.2f emis %.1f n=%d  analytic/screen median %.2f (p25 %.2f p75 %.2f)" % [m, alum, elum, r.size(), ratios[ratios.size() / 2], ratios[ratios.size() / 4], ratios[ratios.size() * 3 / 4]])
		if elum > 0.0 or alum < 0.2:
			continue
		var amb := alum * (_ambient.x * 0.2126 + _ambient.y * 0.7152 + _ambient.z * 0.0722)
		for pr in r:
			var sl: float = pr[0]
			var dl: float = pr[1]
			sdd += dl * dl
			sda += dl * amb
			saa += amb * amb
			ssd += sl * dl
			ssa += sl * amb
			cnt += 1
			_mean_s += sl
			_mean_d += dl
			_mean_a += amb
	_mean_s /= maxf(cnt, 1)
	_mean_d /= maxf(cnt, 1)
	_mean_a /= maxf(cnt, 1)
	var det := sdd * saa - sda * sda
	if cnt > 50 and absf(det) > 1e-12:
		var k1 := (ssd * saa - ssa * sda) / det
		var k2 := (sdd * ssa - sda * ssd) / det
		print("RTCAL fit over %d px: light_scale k1=%.2f  ambient k2=%.2f | mean screen %.3f direct %.3f ambient %.3f" % [cnt, k1, k2, ssd / maxf(sdd, 1e-9) * 0.0 + _mean_s, _mean_d, _mean_a])

func _ensure_textures(buffers: RenderSceneBuffersRD, size: Vector2i) -> void:
	if buffers.has_texture(CTX, "acc0"):
		var f := buffers.get_texture_format(CTX, "acc0")
		if f.width == size.x and f.height == size.y:
			return
		buffers.clear_context(CTX)
	var usage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	if debug == 9:
		usage |= RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	buffers.create_texture(CTX, "raw", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	buffers.create_texture(CTX, "mv", RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	for i in 2:
		buffers.create_texture(CTX, "acc%d" % i, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
		buffers.create_texture(CTX, "td%d" % i, RenderingDevice.DATA_FORMAT_R32_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	_hist_ok = false

static func _u(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids:
		u.add_id(id)
	return u

## Pass 2: glossy filter + add to the frame.
func _composite(buffers: RenderSceneBuffersRD, size: Vector2i) -> void:
	var uniforms := [
		_u(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [buffers.get_color_layer(0)]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_near, buffers.get_texture(CTX, "acc%d" % _parity)]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_near, buffers.get_texture(CTX, "td%d" % _parity)]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_near, buffers.get_texture_slice("forward_clustered", "normal_roughness", 0, 0, 1, 1)]),
		_u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_near, buffers.get_depth_layer(0)]),
	]
	var set := UniformSetCacheRD.get_cache(_comp_shader, 0, uniforms)
	var pc := PackedFloat32Array([float(size.x), float(size.y), blur_radius, 1.0 if debug > 0 else 0.0]).to_byte_array()
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, _comp_pipeline)
	rd.compute_list_bind_uniform_set(cl, set, 0)
	rd.compute_list_set_push_constant(cl, pc, pc.size())
	rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd:
		if _hit_sbt.is_valid() and _sbt_range != 0:
			rd.hit_sbt_range_free(_hit_sbt, _sbt_range)
		for r in [_tlas, _blas, _hit_sbt, _rt_pipeline, _rt_shader, _vbuf, _ibuf, _mat_buf, _light_buf, _ubo, _lin, _near, _trace_shader, _depth_shader, _temporal_shader, _comp_shader]:
			if r.is_valid():
				rd.free_rid(r)


class RTDepthGrab extends CompositorEffect:
	var fx: WeakRef

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_SKY
		needs_normal_roughness = true
		access_resolved_depth = true

	func _render_callback(type: int, render_data: RenderData) -> void:
		if type != EFFECT_CALLBACK_TYPE_POST_SKY or fx == null:
			return
		var owner_fx = fx.get_ref()
		if owner_fx:
			owner_fx.grab_depth(render_data)
