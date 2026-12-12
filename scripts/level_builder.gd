class_name LevelBuilder
extends RefCounted
## Builds chamber geometry out of axis-aligned boxes and keeps a registry of them
## (rift placement and rift collision tunnels need the exact box data).

enum { M_PANEL, M_PFLOOR, M_METAL, M_FLOOR, M_CEIL, M_TRIM, M_CONCRETE, M_GLASS }

const PORTALABLE := {M_PANEL: true, M_PFLOOR: true}
const STYLE := {M_PANEL: 0, M_PFLOOR: 1, M_METAL: 2, M_FLOOR: 3, M_CEIL: 4, M_TRIM: 5, M_CONCRETE: 6}

static var _mats := {}
static var _surface_shader: Shader
static var _emissive_shader: Shader

var root: Node3D
var geo: Node3D
var lights: Node3D
var props: Node3D
var boxes: Array = []          # [{aabb: AABB, body: StaticBody3D, portalable: bool, mat: int}]
var player_start := Vector3.ZERO
var player_yaw := 0.0
var title := ""
var subtitle := ""
var hint := ""
var mood := {}
var cubes: Array = []
var logic := {}                # id -> node with "active" property
var doors: Array = []
var fields: Array = []
var exit_area: Area3D
var bounds := AABB(Vector3(-50, -40, -50), Vector3(100, 80, 100))
var menu_cam := [Vector3(0, 3, 6), Vector3(0, 2, 0)]
var demo: Array = []            # [[eye, target, rift_index], ...] for menu / tests
var solution: Array = []        # scripted bot solution, see SolutionRunner
var emitters: Array = []        # [{aabb, color (linear), energy}] glowing fixtures (for ray tracing)
var area_lights: Array = []     # [{center, u, v, n, color (linear), energy}] (for ray tracing)
var sun_light: DirectionalLight3D

func _init(parent: Node3D) -> void:
	root = Node3D.new()
	root.name = "Level"
	parent.add_child(root)
	geo = _child("Geometry")
	lights = _child("Lights")
	props = _child("Props")

func _child(n: String) -> Node3D:
	var c := Node3D.new()
	c.name = n
	root.add_child(c)
	return c

# ---------------------------------------------------------------- materials

static func material(m: int) -> Material:
	if _mats.has(m):
		return _mats[m]
	var mat: ShaderMaterial = ShaderMaterial.new()
	if m == M_GLASS:
		mat.shader = load("res://shaders/glass.gdshader")
	else:
		if _surface_shader == null:
			_surface_shader = load("res://shaders/surface.gdshader")
		mat.shader = _surface_shader
		mat.set_shader_parameter("style", STYLE[m])
	_mats[m] = mat
	return mat

static func emissive_material(color: Color, energy: float, pattern := 0) -> ShaderMaterial:
	var key := "em_%s_%s_%d" % [color.to_html(), energy, pattern]
	if _mats.has(key):
		return _mats[key]
	if _emissive_shader == null:
		_emissive_shader = load("res://shaders/emissive.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _emissive_shader
	mat.set_shader_parameter("color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("energy", energy)
	mat.set_shader_parameter("pattern", pattern)
	_mats[key] = mat
	return mat

static func custom_material(shader_path: String, params := {}) -> ShaderMaterial:
	var key := shader_path + str(params)
	if _mats.has(key):
		return _mats[key]
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	for k in params:
		mat.set_shader_parameter(k, params[k])
	_mats[key] = mat
	return mat

# ---------------------------------------------------------------- boxes

func box(mn: Vector3, mx: Vector3, m: int, collide := true) -> StaticBody3D:
	var size := mx - mn
	if size.x <= 0.001 or size.y <= 0.001 or size.z <= 0.001:
		return null
	var center := (mn + mx) * 0.5
	var body := StaticBody3D.new()
	body.collision_layer = Game.L_WORLD
	body.collision_mask = 0
	body.position = center
	geo.add_child(body)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material(m)
	if m == M_GLASS:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	body.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		body.add_child(cs)
	var portalable: bool = PORTALABLE.has(m)
	body.set_meta("portalable", portalable)
	body.set_meta("box_index", boxes.size())
	boxes.append({"aabb": AABB(mn, size), "body": body, "portalable": portalable, "mat": m})
	return body

## A planar slab. axis: 0=X,1=Y,2=Z. The visible face sits at `coord` and looks
## toward `facing` (+1/-1) along the axis; the slab extends `thick` behind it.
## u/v ranges: axis X -> (z, y), axis Y -> (x, z), axis Z -> (x, y).
## patches: [[u0,u1,v0,v1,mat], ...]   holes: [[u0,u1,v0,v1], ...]
func plane(axis: int, coord: float, facing: int, u0: float, u1: float, v0: float, v1: float, m: int, thick := 1.0, patches := [], holes := []) -> void:
	var rects: Array = [Rect2(u0, v0, u1 - u0, v1 - v0)]
	var cutters: Array = []
	for p in patches:
		cutters.append(Rect2(p[0], p[2], p[1] - p[0], p[3] - p[2]))
	for h in holes:
		cutters.append(Rect2(h[0], h[2], h[1] - h[0], h[3] - h[2]))
	for c in cutters:
		rects = subtract_rects(rects, c)
	for r in rects:
		_plane_box(axis, coord, facing, r, m, thick)
	for p in patches:
		var pr := Rect2(p[0], p[2], p[1] - p[0], p[3] - p[2])
		var pieces: Array = [pr]
		for h in holes:
			pieces = subtract_rects(pieces, Rect2(h[0], h[2], h[1] - h[0], h[3] - h[2]))
		for r in pieces:
			_plane_box(axis, coord, facing, r, p[4], thick)

func _plane_box(axis: int, coord: float, facing: int, r: Rect2, m: int, thick: float) -> void:
	var d0 := coord - thick if facing > 0 else coord
	var d1 := coord if facing > 0 else coord + thick
	var mn := Vector3()
	var mx := Vector3()
	match axis:
		0:
			mn = Vector3(d0, r.position.y, r.position.x)
			mx = Vector3(d1, r.end.y, r.end.x)
		1:
			mn = Vector3(r.position.x, d0, r.position.y)
			mx = Vector3(r.end.x, d1, r.end.y)
		_:
			mn = Vector3(r.position.x, r.position.y, d0)
			mx = Vector3(r.end.x, r.end.y, d1)
	box(mn, mx, m)

static func subtract_rects(rects: Array, c: Rect2) -> Array:
	var out: Array = []
	for r: Rect2 in rects:
		if not r.intersects(c):
			out.append(r)
			continue
		var x0 := r.position.x
		var x1 := r.end.x
		var y0 := r.position.y
		var y1 := r.end.y
		var cx0 := maxf(c.position.x, x0)
		var cx1 := minf(c.end.x, x1)
		var cy0 := maxf(c.position.y, y0)
		var cy1 := minf(c.end.y, y1)
		if cx0 - x0 > 0.001:
			out.append(Rect2(x0, y0, cx0 - x0, y1 - y0))
		if x1 - cx1 > 0.001:
			out.append(Rect2(cx1, y0, x1 - cx1, y1 - y0))
		if cy0 - y0 > 0.001:
			out.append(Rect2(cx0, y0, cx1 - cx0, cy0 - y0))
		if y1 - cy1 > 0.001:
			out.append(Rect2(cx0, cy1, cx1 - cx0, y1 - cy1))
	return out

## Subtract box b from box a, returning up to 6 AABBs.
static func subtract_aabb(a: AABB, b: AABB) -> Array:
	if not a.intersects(b):
		return [a]
	var out: Array = []
	var mn := a.position
	var mx := a.end
	var bmn := b.position
	var bmx := b.end
	for ax in 3:
		if bmn[ax] > mn[ax] + 0.0005:
			var pmx := mx
			pmx[ax] = bmn[ax]
			out.append(AABB(mn, pmx - mn))
			mn[ax] = bmn[ax]
		if bmx[ax] < mx[ax] - 0.0005:
			var pmn := mn
			pmn[ax] = bmx[ax]
			out.append(AABB(pmn, mx - pmn))
			mx[ax] = bmx[ax]
	return out

func _spec(cfg: Dictionary, key: String, default_mat: int) -> Dictionary:
	var v = cfg.get(key, default_mat)
	if v is Dictionary:
		var d: Dictionary = v.duplicate()
		if not d.has("mat"):
			d["mat"] = default_mat
		return d
	return {"mat": int(v)}

## A closed room with interior bounds mn..mx. cfg keys: floor, ceiling, north(-z),
## south(+z), west(-x), east(+x). Each is a material or {mat, patches, holes, skip}.
func room(mn: Vector3, mx: Vector3, cfg := {}, t := 1.0) -> void:
	var f := _spec(cfg, "floor", M_FLOOR)
	if not f.get("skip", false):
		plane(1, mn.y, 1, mn.x - t, mx.x + t, mn.z - t, mx.z + t, f.mat, t, f.get("patches", []), f.get("holes", []))
	var c := _spec(cfg, "ceiling", M_CEIL)
	if not c.get("skip", false):
		plane(1, mx.y, -1, mn.x - t, mx.x + t, mn.z - t, mx.z + t, c.mat, t, c.get("patches", []), c.get("holes", []))
	var n := _spec(cfg, "north", M_METAL)
	if not n.get("skip", false):
		plane(2, mn.z, 1, mn.x - t, mx.x + t, mn.y, mx.y, n.mat, t, n.get("patches", []), n.get("holes", []))
	var s := _spec(cfg, "south", M_METAL)
	if not s.get("skip", false):
		plane(2, mx.z, -1, mn.x - t, mx.x + t, mn.y, mx.y, s.mat, t, s.get("patches", []), s.get("holes", []))
	var w := _spec(cfg, "west", M_METAL)
	if not w.get("skip", false):
		plane(0, mn.x, 1, mn.z, mx.z, mn.y, mx.y, w.mat, t, w.get("patches", []), w.get("holes", []))
	var e := _spec(cfg, "east", M_METAL)
	if not e.get("skip", false):
		plane(0, mx.x, -1, mn.z, mx.z, mn.y, mx.y, e.mat, t, e.get("patches", []), e.get("holes", []))

## Decorative skirting light strip along a wall base etc. (no collision)
func strip(mn: Vector3, mx: Vector3, color := Color(1.0, 0.93, 0.82), energy := 4.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = mx - mn
	mi.mesh = bm
	mi.position = (mn + mx) * 0.5
	mi.material_override = emissive_material(color, energy, 1)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	geo.add_child(mi)
	_add_emitter(AABB(mn, mx - mn), color, energy)
	return mi

func _add_emitter(a: AABB, color: Color, energy: float, lit := false) -> void:
	emitters.append({"aabb": a.abs(), "color": color.srgb_to_linear(), "energy": energy, "lit": lit})

static func _xf_aabb(xf: Transform3D, size: Vector3) -> AABB:
	var h := size * 0.5
	var out := AABB(xf * -h, Vector3.ZERO)
	for i in 8:
		var c := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		out = out.expand(xf * c)
	return out

## Ceiling / wall light fixture: glowing diffuser plus a real area light.
## `normal` is the direction the panel emits toward.
func light_panel(center: Vector3, size: Vector2, normal: Vector3, energy := 6.0, color := Color(0.96, 0.98, 1.0), shadows := true, range_m := 24.0) -> AreaLight3D:
	var basis := _basis_from_normal(normal)
	var housing := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(size.x + 0.12, size.y + 0.12, 0.08)
	housing.mesh = hb
	housing.material_override = material(M_TRIM)
	housing.transform = Transform3D(basis, center - normal * 0.03)
	geo.add_child(housing)
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size
	mi.mesh = qm
	mi.material_override = emissive_material(color, energy * 1.6, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(basis, center + normal * 0.015)
	geo.add_child(mi)
	_add_emitter(_xf_aabb(mi.transform, Vector3(size.x, size.y, 0.01)), color, energy * 1.6, true)
	area_lights.append({"center": center + normal * 0.03, "u": basis.x * size.x * 0.5, "v": basis.y * size.y * 0.5, "n": normal.normalized(), "color": color.srgb_to_linear(), "energy": energy * 0.055, "range": range_m, "att": 0.7})
	var l := AreaLight3D.new()
	l.area_size = size
	l.area_normalize_energy = false
	l.light_energy = energy * 0.055
	l.light_color = color
	l.area_range = range_m
	l.area_attenuation = 0.7
	l.shadow_enabled = shadows and not Game.cmd.has("noalshadow")
	l.light_volumetric_fog_energy = 0.6
	# lights emit along their local -Z
	l.transform = Transform3D(_basis_from_normal(-normal), center + normal * 0.03)
	lights.add_child(l)
	return l

## Soft shadowless wash light along a line (skirting uplights). Emits toward `normal`.
func wash_light(a: Vector3, b: Vector3, normal: Vector3, color: Color, energy := 0.45, range_m := 4.0, att := 1.2) -> AreaLight3D:
	var n := normal.normalized()
	var along := b - a
	var length := along.length()
	if length < 0.2:
		return null
	var dir := along / length
	var side := n.cross(dir).normalized()
	var center := (a + b) * 0.5
	var l := AreaLight3D.new()
	l.area_size = Vector2(length, 0.1)
	l.area_normalize_energy = false
	l.light_energy = energy
	l.light_color = color
	l.area_range = range_m
	l.area_attenuation = att
	l.shadow_enabled = false
	l.light_volumetric_fog_energy = 0.8
	l.light_specular = 0.6
	l.transform = Transform3D(Basis(dir, -side, -n), center)
	lights.add_child(l)
	area_lights.append({"center": center, "u": dir * length * 0.5, "v": side * 0.05, "n": n, "color": color.srgb_to_linear(), "energy": energy, "range": range_m, "att": att})
	return l

## Linear light blade from a to b (axis-aligned), emitting toward `normal`.
## A thin glowing bar plus a matching long area light: gives long streak
## reflections on the polished floors.
func light_bar(a: Vector3, b: Vector3, normal: Vector3, width := 0.14, energy := 14.0, color := Color(0.95, 0.97, 1.0), shadows := true, range_m := 18.0) -> AreaLight3D:
	var n := normal.normalized()
	var along := (b - a)
	var length := along.length()
	var dir := along / length
	var center := (a + b) * 0.5
	var side := n.cross(dir).normalized()
	var basis := Basis(dir, side, n)
	var housing := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(length + 0.08, width + 0.1, 0.1)
	housing.mesh = hb
	housing.material_override = material(M_TRIM)
	housing.transform = Transform3D(basis, center - n * 0.045)
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	geo.add_child(housing)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(length, width, 0.02)
	mi.mesh = bm
	mi.material_override = emissive_material(color, energy * 1.6, 1)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(basis, center + n * 0.012)
	geo.add_child(mi)
	_add_emitter(_xf_aabb(mi.transform, bm.size), color, energy * 1.6, true)
	area_lights.append({"center": center + n * 0.035, "u": dir * length * 0.5, "v": side * maxf(width, 0.12) * 0.5, "n": n, "color": color.srgb_to_linear(), "energy": energy * 0.055, "range": range_m, "att": 0.7})
	var l := AreaLight3D.new()
	l.area_size = Vector2(length, maxf(width, 0.12))
	l.area_normalize_energy = false
	l.light_energy = energy * 0.055
	l.light_color = color
	l.area_range = range_m
	l.area_attenuation = 0.7
	l.shadow_enabled = shadows and not Game.cmd.has("noalshadow")
	l.light_volumetric_fog_energy = 0.5
	l.light_specular = 1.0
	# area lights emit along local -Z; local X spans area_size.x
	l.transform = Transform3D(Basis(dir, -side, -n), center + n * 0.035)
	lights.add_child(l)
	return l

func omni(pos: Vector3, color: Color, energy: float, rng: float, shadows := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.shadow_enabled = shadows and not Game.cmd.has("noalshadow")
	l.omni_attenuation = 1.4
	lights.add_child(l)
	return l

func spot(pos: Vector3, target: Vector3, color: Color, energy: float, rng: float, angle := 35.0, shadows := true) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.spot_range = rng
	l.spot_angle = angle
	l.spot_angle_attenuation = 0.8
	l.shadow_enabled = shadows and not Game.cmd.has("noalshadow")
	l.light_size = 0.15
	lights.add_child(l)
	l.look_at_from_position(pos, target, Vector3.UP if absf((target - pos).normalized().y) < 0.99 else Vector3.FORWARD)
	return l

static func _basis_from_normal(n: Vector3) -> Basis:
	n = n.normalized()
	var up := Vector3.UP if absf(n.y) < 0.99 else Vector3(0, 0, -1)
	var x := up.cross(n).normalized()
	var y := n.cross(x).normalized()
	return Basis(x, y, n)

func fog_volume(mn: Vector3, mx: Vector3, density := 0.04, albedo := Color(1, 1, 1)) -> FogVolume:
	var fv := FogVolume.new()
	fv.size = mx - mn
	fv.position = (mn + mx) * 0.5
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm := FogMaterial.new()
	fm.density = density
	fm.albedo = albedo
	fm.edge_fade = 0.5
	fm.density_texture = _dust_noise()
	fv.material = fm
	lights.add_child(fv)
	return fv

static var _dust: NoiseTexture3D

## Shared wispy dust density for light shafts (values ~0.2..1, tiles seamlessly).
static func _dust_noise() -> NoiseTexture3D:
	if _dust:
		return _dust
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.05
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.2, 0.2, 0.2))
	ramp.set_color(1, Color(1, 1, 1))
	_dust = NoiseTexture3D.new()
	_dust.width = 48
	_dust.height = 48
	_dust.depth = 48
	_dust.seamless = true
	_dust.normalize = true
	_dust.color_ramp = ramp
	_dust.noise = n
	return _dust

## Glowing molten pool + kill volume.
func slag(mn: Vector3, mx: Vector3, light := true) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(mx.x - mn.x, mx.z - mn.z)
	pm.subdivide_width = int(pm.size.x * 2.0)
	pm.subdivide_depth = int(pm.size.y * 2.0)
	mi.mesh = pm
	mi.position = Vector3((mn.x + mx.x) * 0.5, mx.y, (mn.z + mx.z) * 0.5)
	mi.material_override = custom_material("res://shaders/slag.gdshader")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	geo.add_child(mi)
	kill_zone(Vector3(mn.x, mx.y - 6.0, mn.z), Vector3(mx.x, mx.y - 0.35, mx.z))
	if light:
		# a few warm uplights so the glow actually lights the pit walls
		var sx := mx.x - mn.x
		var sz := mx.z - mn.z
		var nx := maxi(1, int(round(sx / 7.0)))
		var nz := maxi(1, int(round(sz / 7.0)))
		for i in nx:
			for j in nz:
				var p := Vector3(mn.x + sx * (i + 0.5) / nx, mx.y + 0.6, mn.z + sz * (j + 0.5) / nz)
				var l := omni(p, Color(1.0, 0.36, 0.08), 2.0, 7.5, false)
				l.light_volumetric_fog_energy = 1.5

func kill_zone(mn: Vector3, mx: Vector3) -> Area3D:
	var a := Area3D.new()
	a.collision_layer = Game.L_TRIGGER
	a.collision_mask = Game.L_PLAYER | Game.L_PROPS
	a.position = (mn + mx) * 0.5
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = mx - mn
	cs.shape = sh
	a.add_child(cs)
	a.add_to_group("kill_zone")
	props.add_child(a)
	a.body_entered.connect(func(b: Node3D) -> void:
		if b.has_method("on_killed"):
			b.on_killed())
	return a

func label(text: String, pos: Vector3, normal: Vector3, size := 0.5, color := Color(0.85, 0.9, 1.0), energy := 1.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 128
	l.pixel_size = size / 128.0
	l.modulate = Color(color.r * energy, color.g * energy, color.b * energy, 1.0)
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.font = Game.get_meta("font_bold") if Game.has_meta("font_bold") else null
	l.transform = Transform3D(_basis_from_normal(normal), pos + normal * 0.01)
	geo.add_child(l)
	return l

func sun(direction: Vector3, energy := 2.0, color := Color(1.0, 0.92, 0.8)) -> DirectionalLight3D:
	var l := DirectionalLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.shadow_enabled = true
	l.light_angular_distance = 0.6
	l.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	l.directional_shadow_max_distance = 80.0
	l.light_volumetric_fog_energy = 6.0
	lights.add_child(l)
	sun_light = l
	var d := direction.normalized()
	l.look_at_from_position(Vector3.ZERO, d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)
	return l

## Find the registered box hit by a collider.
func box_of(body: Object) -> Dictionary:
	if body is StaticBody3D and body.has_meta("box_index"):
		var i: int = body.get_meta("box_index")
		if i >= 0 and i < boxes.size():
			return boxes[i]
	return {}

func exit_trigger(mn: Vector3, mx: Vector3) -> Area3D:
	var a := Area3D.new()
	a.collision_layer = Game.L_TRIGGER
	a.collision_mask = Game.L_PLAYER
	a.position = (mn + mx) * 0.5
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = mx - mn
	cs.shape = sh
	a.add_child(cs)
	props.add_child(a)
	a.body_entered.connect(func(body: Node3D) -> void:
		if body.is_in_group("player"):
			Game.exit_reached.emit())
	exit_area = a
	return a
