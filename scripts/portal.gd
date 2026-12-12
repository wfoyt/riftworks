class_name Portal
extends Node3D
## One rift: visuals, recursive view cameras and geometry data.
## Local frame: +X right, +Y up, +Z out of the surface. Origin = hole center.

const HW := 0.6           # physical hole half-width
const HH := 1.09          # physical hole half-height
const VW := 0.66          # visual half-width
const VH := 1.12          # visual half-height
const PRISM_DEPTH := 0.34
const MAX_DEPTH := 3

var index := 0
var color := Color(0.13, 0.85, 1.0)
var box_index := -1
var placed := false
var linked := false
var tunnel_bodies: Array = []
var open_t := 1.0
var flash := 0.0
var rendered_levels := 0

var surface: MeshInstance3D
var halo: MeshInstance3D
var light: OmniLight3D
var particles: GPUParticles3D
var burst: GPUParticles3D
var mat: ShaderMaterial
var halo_mat: ShaderMaterial
var viewports: Array[SubViewport] = []
var cameras: Array[Camera3D] = []

static var _prism: ArrayMesh
static var _points_tex: ImageTexture
static var _normals_tex: ImageTexture

func setup(idx: int, col: Color, portal_env: Environment) -> void:
	index = idx
	color = col
	name = "Rift%d" % idx
	visible = false
	_build_visuals()
	_build_views(portal_env)

func _build_visuals() -> void:
	if _prism == null:
		_prism = _make_prism()
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/portal.gdshader")
	mat.set_shader_parameter("rift_color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("half_size", Vector2(VW, VH))
	surface = MeshInstance3D.new()
	surface.mesh = _prism
	surface.material_override = mat
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	surface.extra_cull_margin = 1.0
	add_child(surface)

	halo_mat = ShaderMaterial.new()
	halo_mat.shader = load("res://shaders/portal_halo.gdshader")
	halo_mat.set_shader_parameter("rift_color", Vector3(color.r, color.g, color.b))
	halo_mat.set_shader_parameter("half_size", Vector2(VW, VH))
	halo = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(VW * 2.0 + 0.8, VH * 2.0 + 0.8)
	halo.mesh = qm
	halo.position = Vector3(0, 0, 0.006)
	halo.material_override = halo_mat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(halo)

	light = OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.4
	light.omni_range = 4.5
	light.omni_attenuation = 1.6
	light.shadow_enabled = true
	light.light_size = 0.4
	light.light_volumetric_fog_energy = 1.2
	light.light_specular = 0.12
	light.position = Vector3(0, 0, 0.5)
	add_child(light)

	_make_particle_textures()
	particles = _make_particles(56, 1.6, false)
	add_child(particles)
	burst = _make_particles(90, 0.7, true)
	add_child(burst)

func _make_particles(amount: int, life: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.emitting = not one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-3, -3, -1), Vector3(6, 6, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	pm.emission_point_texture = _points_tex
	pm.emission_normal_texture = _normals_tex
	pm.emission_point_count = _points_tex.get_width()
	pm.direction = Vector3(1, 0, 0)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.6 if one_shot else 0.05
	pm.initial_velocity_max = 2.2 if one_shot else 0.35
	pm.gravity = Vector3(0, -1.5 if one_shot else 0.0, 0)
	pm.damping_min = 0.5
	pm.damping_max = 1.5
	pm.scale_min = 0.6
	pm.scale_max = 1.6
	pm.turbulence_enabled = not one_shot
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 1.2
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/spark.gdshader")
	sm.set_shader_parameter("color", Vector3(color.r, color.g, color.b))
	sm.set_shader_parameter("energy", 7.0)
	q.material = sm
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

static func _make_particle_textures() -> void:
	if _points_tex != null:
		return
	var n := 96
	var pts := Image.create(n, 1, false, Image.FORMAT_RGBF)
	var nrm := Image.create(n, 1, false, Image.FORMAT_RGBF)
	for i in n:
		var a := TAU * float(i) / n
		var c := cos(a)
		var s := sin(a)
		# squircle (|x|^4 + |y|^4 = 1) boundary
		var r := 1.0 / pow(pow(absf(c), 4.0) + pow(absf(s), 4.0), 0.25)
		var x := c * r * VW
		var y := s * r * VH
		pts.set_pixel(i, 0, Color(x, y, 0.02))
		var d := Vector3(c * 0.8, s * 0.8, 0.6).normalized()
		nrm.set_pixel(i, 0, Color(d.x, d.y, d.z))
	_points_tex = ImageTexture.create_from_image(pts)
	_normals_tex = ImageTexture.create_from_image(nrm)

static func _make_prism() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z0 := 0.004
	var z1 := -PRISM_DEPTH
	var w := VW
	var h := VH
	var quads := [
		[Vector3(-w, -h, z0), Vector3(w, -h, z0), Vector3(w, h, z0), Vector3(-w, h, z0)],
		[Vector3(w, -h, z1), Vector3(-w, -h, z1), Vector3(-w, h, z1), Vector3(w, h, z1)],
		[Vector3(-w, -h, z1), Vector3(-w, -h, z0), Vector3(-w, h, z0), Vector3(-w, h, z1)],
		[Vector3(w, -h, z0), Vector3(w, -h, z1), Vector3(w, h, z1), Vector3(w, h, z0)],
		[Vector3(-w, h, z0), Vector3(w, h, z0), Vector3(w, h, z1), Vector3(-w, h, z1)],
		[Vector3(-w, -h, z1), Vector3(w, -h, z1), Vector3(w, -h, z0), Vector3(-w, -h, z0)],
	]
	for q in quads:
		for idx in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[idx])
	st.generate_normals()
	return st.commit()

func _build_views(portal_env: Environment) -> void:
	var parent: Node = self
	for k in MAX_DEPTH:
		var vp := SubViewport.new()
		vp.name = "View%d" % k
		vp.size = Vector2i(64, 64)
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.use_hdr_2d = true
		vp.msaa_3d = Viewport.MSAA_2X
		vp.scaling_3d_scale = [1.0, 0.7, 0.5][k]
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		vp.positional_shadow_atlas_size = 4096
		vp.positional_shadow_atlas_16_bits = true
		vp.audio_listener_enable_3d = false
		vp.gui_disable_input = true
		vp.physics_object_picking = false
		var cam := Camera3D.new()
		cam.environment = portal_env
		cam.cull_mask = 0xFFFFF & ~Game.R_VIEWMODEL
		cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		vp.add_child(cam)
		parent.add_child(vp)
		cam.current = true
		viewports.append(vp)
		cameras.append(cam)
		mat.set_shader_parameter("view%d" % k, vp.get_texture())
		parent = vp

func set_portal_env(env: Environment) -> void:
	for c in cameras:
		c.environment = env

func place(xf: Transform3D, box_idx: int) -> void:
	global_transform = xf
	box_index = box_idx
	placed = true
	visible = true
	open_t = 0.0
	flash = 1.0
	burst.restart()
	burst.emitting = true
	reset_physics_interpolation()

func remove() -> void:
	placed = false
	linked = false
	visible = false
	box_index = -1
	tunnel_bodies.clear()
	disable_views()

func disable_views() -> void:
	rendered_levels = 0
	for vp in viewports:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

func local_of(p: Vector3) -> Vector3:
	return global_transform.affine_inverse() * p

func normal() -> Vector3:
	return global_transform.basis.z

func _process(delta: float) -> void:
	if not placed:
		return
	open_t = minf(1.0, open_t + delta / 0.38)
	flash = maxf(0.0, flash - delta * 3.0)
	var e := _ease_out_back(open_t)
	mat.set_shader_parameter("open_amount", e)
	mat.set_shader_parameter("flash", flash)
	mat.set_shader_parameter("linked", 1.0 if linked else 0.0)
	halo_mat.set_shader_parameter("open_amount", e)
	halo_mat.set_shader_parameter("flash", flash)
	light.light_energy = (0.55 + flash * 3.0) * clampf(open_t * 1.5, 0.0, 1.0)

static func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)

## Near-plane distance for a virtual camera looking out through this rift: the
## closest corner of the rift window along the view axis. Everything visible
## through the window lies beyond it, so this trims the space behind the wall
## (and the volumetric fog accumulated there) without cutting anything visible.
func near_for(xf: Transform3D, min_near: float) -> float:
	var view := xf.affine_inverse()
	var d := INF
	for c in [Vector3(-VW, -VH, 0), Vector3(VW, -VH, 0), Vector3(VW, VH, 0), Vector3(-VW, VH, 0)]:
		var v: Vector3 = view * (global_transform * c)
		d = minf(d, -v.z)
	return maxf(min_near, d * 0.985 - 0.01)

const CORNERS := [Vector3(-VW, -VH, 0), Vector3(VW, -VH, 0), Vector3(VW, VH, 0), Vector3(-VW, VH, 0)]

## NDC rectangle (-1..1) covered by this rift's window when seen from a camera,
## clipped to the near plane and the screen. Empty when not visible.
func screen_rect(xf: Transform3D, proj: Projection, near: float) -> Rect2:
	if local_of(xf.origin).z < 0.002:
		return Rect2()
	var view := xf.affine_inverse() * global_transform
	var pts: Array[Vector3] = []
	for c: Vector3 in CORNERS:
		pts.append(view * c)
	var poly: Array[Vector3] = []
	for i in 4:
		var a := pts[i]
		var b := pts[(i + 1) % 4]
		var a_in := a.z <= -near
		var b_in := b.z <= -near
		if a_in:
			poly.append(a)
		if a_in != b_in:
			poly.append(a.lerp(b, (-near - a.z) / (b.z - a.z)))
	if poly.is_empty():
		return Rect2()
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for v in poly:
		var c4 := proj * Vector4(v.x, v.y, v.z, 1.0)
		var ndc := Vector2(c4.x, c4.y) / c4.w
		mn = mn.min(ndc)
		mx = mx.max(ndc)
	return Rect2(mn, mx - mn).intersection(Rect2(-1.0, -1.0, 2.0, 2.0))

func visible_from(xf: Transform3D, fov: float, aspect: float, near: float) -> bool:
	return screen_rect(xf, Projection.create_perspective(fov, aspect, near, 1000.0, false), near).has_area()

## Update this rift's view chain. T maps "in front of this rift" to "out of the other".
## Level k renders the world beyond the other rift from T^(k+1) * camera; deeper
## levels are only rendered while this rift is visible inside the previous window.
## Each level renders only the screen rectangle its window covers (off-centre
## frustum into a right-sized viewport), so small or distant rifts are cheap.
func update_views(main_cam: Camera3D, T: Transform3D, other: Portal, max_depth: int, vp_size: Vector2i) -> Array:
	var positions: Array = [Vector3(1e6, 1e6, 1e6), Vector3(1e6, 1e6, 1e6), Vector3(1e6, 1e6, 1e6)]
	var cam_xf := main_cam.global_transform
	var fov := main_cam.fov
	var W := float(vp_size.x)
	var H := float(maxi(vp_size.y, 1))
	var aspect := W / H
	var near := main_cam.near
	var proj := Projection.create_perspective(fov, aspect, near, 1000.0, false)
	var tan_h := tan(deg_to_rad(fov) * 0.5)
	var levels := 0
	var win := screen_rect(cam_xf, proj, near) if linked else Rect2()
	var uv_rects: Array = [Vector4(0, 0, 1, 1), Vector4(0, 0, 1, 1), Vector4(0, 0, 1, 1)]
	if win.has_area():
		var cur := cam_xf
		var self_in_front := other.normal().dot(global_position - other.global_position) > 0.01
		for k in mini(max_depth, MAX_DEPTH):
			var nxt := T * cur
			var cam := cameras[k]
			var vp := viewports[k]
			# pixel rect of the window (y down), padded a little for the rim shimmer
			var px0 := floorf((win.position.x * 0.5 + 0.5) * W) - 6.0
			var px1 := ceilf((win.end.x * 0.5 + 0.5) * W) + 6.0
			var py0 := floorf((0.5 - win.end.y * 0.5) * H) - 6.0
			var py1 := ceilf((0.5 - win.position.y * 0.5) * H) + 6.0
			px0 = maxf(px0, 0.0)
			py0 = maxf(py0, 0.0)
			px1 = minf(px1, W)
			py1 = minf(py1, H)
			var need := Vector2i(int(px1 - px0), int(py1 - py0))
			var sz := _pick_size(vp.size, need, vp_size)
			if vp.size != sz:
				vp.size = sz
			# grow the rect to the viewport size around the needed centre, inside the screen
			var cx := (px0 + px1) * 0.5
			var cy := (py0 + py1) * 0.5
			var rx := clampf(roundf(cx - sz.x * 0.5), 0.0, W - sz.x)
			var ry := clampf(roundf(cy - sz.y * 0.5), 0.0, H - sz.y)
			var x0 := rx / W * 2.0 - 1.0
			var x1 := (rx + sz.x) / W * 2.0 - 1.0
			var yt := 1.0 - ry / H * 2.0
			var yb := 1.0 - (ry + sz.y) / H * 2.0
			var cn := other.near_for(nxt, near)
			var h := cn * tan_h
			cam.projection = Camera3D.PROJECTION_FRUSTUM
			cam.set_frustum((yt - yb) * h, Vector2((x0 + x1) * 0.5 * h * aspect, (yt + yb) * 0.5 * h), cn, main_cam.far)
			cam.global_transform = nxt
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			positions[k] = nxt.origin
			uv_rects[k] = Vector4(rx / W, ry / H, sz.x / W, sz.y / H)
			levels = k + 1
			if not self_in_front:
				break
			var inner := screen_rect(nxt, proj, near).intersection(win)
			if not inner.has_area():
				break
			win = inner
			cur = nxt
	for k in range(levels, MAX_DEPTH):
		viewports[k].render_target_update_mode = SubViewport.UPDATE_DISABLED
	rendered_levels = levels
	mat.set_shader_parameter("levels", levels)
	mat.set_shader_parameter("cam0", cam_xf.origin)
	mat.set_shader_parameter("cam1", positions[0])
	mat.set_shader_parameter("cam2", positions[1])
	mat.set_shader_parameter("rect1", uv_rects[0])
	mat.set_shader_parameter("rect2", uv_rects[1])
	mat.set_shader_parameter("rect3", uv_rects[2])
	return positions

## Viewport size with hysteresis: grow in 64 px steps, shrink only when the
## needed area falls well below the current one (avoids reallocating every frame).
static func _pick_size(cur: Vector2i, need: Vector2i, screen: Vector2i) -> Vector2i:
	need = need.clamp(Vector2i(16, 16), screen)
	var fits := cur.x >= need.x and cur.y >= need.y and cur.x <= screen.x and cur.y <= screen.y
	if fits and float(cur.x * cur.y) <= 2.2 * float(need.x * need.y) + 4096.0:
		return cur
	var step := 64
	var nx := mini(screen.x, ((need.x + step - 1) / step) * step + step / 2)
	var ny := mini(screen.y, ((need.y + step - 1) / step) * step + step / 2)
	return Vector2i(nx, ny)
