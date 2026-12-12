class_name PortalManager
extends Node3D
## Owns both rifts: placement, recursive rendering, ray tracing through rifts,
## and passage of physics bodies ("travelers") through them.

signal portal_placed(index: int)
signal portal_failed(index: int, pos: Vector3, normal: Vector3)
signal portals_cleared

const TUNNEL_DEPTH := 2.6
const TRIGGER_FRONT := 1.3
const FLIP := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
const FAR := Vector3(1e6, 1e6, 1e6)

var builder: LevelBuilder
var portals: Array[Portal] = []
var travelers: Array = []
var cut_root: Node3D
var _state := {}       # traveler instance id -> {prev: [float, float], exc: {}}
var portal_env: Environment
var enabled := true    # rift gun available

func setup(b: LevelBuilder, main_env: Environment) -> void:
	builder = b
	name = "PortalManager"
	process_priority = 50
	process_physics_priority = 50
	portal_env = WorldEnv.make_portal_env(main_env)
	cut_root = Node3D.new()
	cut_root.name = "Cuts"
	add_child(cut_root)
	for i in 2:
		var p := Portal.new()
		p.setup(i, Game.COLOR_A if i == 0 else Game.COLOR_B, portal_env)
		add_child(p)
		portals.append(p)
	_reset_globals()

func _exit_tree() -> void:
	_reset_globals()

func _reset_globals() -> void:
	for s in ["a", "b"]:
		RenderingServer.global_shader_parameter_set("portal_clip_" + s, Vector4(0, 1, 0, -100000))
		for k in 3:
			RenderingServer.global_shader_parameter_set("portal_cam_%s%d" % [s, k + 1], FAR)

func is_linked() -> bool:
	return portals[0].placed and portals[1].placed

## Transform taking space in front of rift i to space out of the other rift.
func transfer(i: int) -> Transform3D:
	return portals[1 - i].global_transform * FLIP * portals[i].global_transform.affine_inverse()

# ------------------------------------------------------------------ travelers

func register(t: PhysicsBody3D) -> void:
	if not travelers.has(t):
		travelers.append(t)

func unregister(t: PhysicsBody3D) -> void:
	travelers.erase(t)
	_state.erase(t.get_instance_id())

func _st(t: Object) -> Dictionary:
	var id := t.get_instance_id()
	if not _state.has(id):
		_state[id] = {"prev": [NAN, NAN], "exc": {}}
	return _state[id]

func _physics_process(_delta: float) -> void:
	for t in travelers.duplicate():
		if not is_instance_valid(t) or not t.is_inside_tree():
			travelers.erase(t)
			continue
		_update_traveler(t, true)

func _update_traveler(t: PhysicsBody3D, allow_teleport: bool) -> void:
	var st := _st(t)
	var c: Vector3 = t.traveler_center()
	var want := {}
	var in_any := false
	if is_linked():
		for i in 2:
			var p := portals[i]
			var l := p.local_of(c)
			var lateral := absf(l.x) < Portal.HW and absf(l.y) < Portal.HH
			var prev: float = st.prev[i]
			if allow_teleport and lateral and not is_nan(prev) and prev > 0.0 and l.z <= 0.0 and l.z > -1.6:
				_teleport(t, i)
				_update_traveler(t, false)
				return
			st.prev[i] = l.z
			if lateral and l.z > -TUNNEL_DEPTH and l.z < TRIGGER_FRONT:
				in_any = true
				for b in p.tunnel_bodies:
					want[b] = true
	else:
		st.prev = [NAN, NAN]
	var exc: Dictionary = st.exc
	for b in exc.keys():
		if not want.has(b) and is_instance_valid(b):
			t.remove_collision_exception_with(b)
	for b in want.keys():
		if not exc.has(b):
			t.add_collision_exception_with(b)
	st.exc = want
	var base: int = t.traveler_base_mask
	t.collision_mask = base | (Game.L_CUT if in_any else 0)

func _teleport(t: PhysicsBody3D, i: int) -> void:
	var T := transfer(i)
	var exit := portals[1 - i]
	t.portal_teleport(T, exit)
	var st := _st(t)
	var c: Vector3 = t.traveler_center()
	for k in 2:
		st.prev[k] = portals[k].local_of(c).z
	Sfx.play3d("teleport", exit.global_position, -4.0)

## Lateral steering that helps bodies line up with a rift they are moving into.
func assist(center: Vector3, vel: Vector3, delta: float) -> Vector3:
	if not is_linked():
		return vel
	for p in portals:
		var l := p.local_of(center)
		if l.z <= 0.0 or l.z > 2.2:
			continue
		var lv: Vector3 = p.global_transform.basis.inverse() * vel
		if lv.z > -0.8:
			continue
		if absf(l.x) > Portal.HW + 0.6 or absf(l.y) > Portal.HH + 0.6:
			continue
		var floor_like := absf(p.normal().y) > 0.7
		var k := 7.0 * delta
		lv.x = lerpf(lv.x, -l.x * 5.0, clampf(k, 0.0, 1.0))
		if floor_like:
			lv.y = lerpf(lv.y, -l.y * 5.0, clampf(k, 0.0, 1.0))
		return p.global_transform.basis * lv
	return vel

## Camera transform for an eye that may be partway through a rift.
func remap_eye(eye: Transform3D, body_center: Vector3) -> Transform3D:
	if not is_linked():
		return eye
	for i in 2:
		var p := portals[i]
		var lb := p.local_of(body_center)
		if absf(lb.x) > Portal.HW + 0.2 or absf(lb.y) > Portal.HH + 0.2 or lb.z > TRIGGER_FRONT or lb.z < -TUNNEL_DEPTH:
			continue
		var le := p.local_of(eye.origin)
		if le.z < 0.0 and absf(le.x) < Portal.VW + 0.3 and absf(le.y) < Portal.VH + 0.3:
			return transfer(i) * eye
	return eye

# ------------------------------------------------------------------ tracing

## Ray that follows rifts. Returns {hit, position, normal, collider, dir, xform, segments}.
func trace(origin: Vector3, dir: Vector3, max_dist: float, mask: int, exclude_in: Array = [], max_pass := 4) -> Dictionary:
	var exclude: Array[RID] = []
	exclude.assign(exclude_in)
	var space := get_world_3d().direct_space_state
	var o := origin
	var d := dir.normalized()
	var remaining := max_dist
	var acc := Transform3D.IDENTITY
	var segs: Array = []
	for pass_i in max_pass + 1:
		var q := PhysicsRayQueryParameters3D.create(o, o + d * remaining, mask, exclude)
		q.collide_with_areas = false
		var r := space.intersect_ray(q)
		var hit_dist := remaining if r.is_empty() else o.distance_to(r.position)
		var best_p := -1
		var best_t := hit_dist + 0.03
		if is_linked() and pass_i < max_pass:
			for i in 2:
				var p := portals[i]
				var n := p.normal()
				var denom := d.dot(n)
				if denom > -1e-4:
					continue
				var tt := (p.global_position - o).dot(n) / denom
				if tt < -0.001 or tt > best_t:
					continue
				var lp := p.local_of(o + d * tt)
				if absf(lp.x) <= Portal.HW and absf(lp.y) <= Portal.HH:
					best_t = tt
					best_p = i
		if best_p >= 0:
			var hp := o + d * best_t
			segs.append([o, hp, best_p])
			var T := transfer(best_p)
			o = T * hp
			d = (T.basis * d).normalized()
			o += d * 0.003
			remaining -= best_t
			acc = T * acc
			continue
		var end := o + d * hit_dist
		segs.append([o, end, -1])
		return {
			"hit": not r.is_empty(), "position": end, "normal": r.get("normal", Vector3.ZERO),
			"collider": r.get("collider"), "dir": d, "xform": acc, "segments": segs,
		}
	return {"hit": false, "position": o, "normal": Vector3.ZERO, "collider": null, "dir": d, "xform": acc, "segments": segs}

## Point `dist` along a (rift-following) ray, stopping short of geometry.
func path_point(origin: Vector3, dir: Vector3, dist: float, mask: int, exclude: Array, margin: float) -> Dictionary:
	var r := trace(origin, dir, dist, mask, exclude)
	var pos: Vector3 = r.position
	if r.hit:
		var segs: Array = r.segments
		var last: Array = segs[segs.size() - 1]
		var seg_len := (last[1] as Vector3).distance_to(last[0])
		pos = (last[1] as Vector3) - (r.dir as Vector3) * minf(margin, seg_len)
	return {"position": pos, "xform": r.xform}

# ------------------------------------------------------------------ placement

static func _axis_index(v: Vector3) -> int:
	var a := v.abs()
	if a.x >= a.y and a.x >= a.z:
		return 0
	return 1 if a.y >= a.z else 2

static func _snap(v: Vector3) -> Vector3:
	var i := _axis_index(v)
	var o := Vector3.ZERO
	o[i] = signf(v[i]) if v[i] != 0.0 else 1.0
	return o

func fire(idx: int, origin: Vector3, dir: Vector3, exclude: Array = []) -> Dictionary:
	var r := trace(origin, dir, 160.0, Game.L_WORLD | Game.L_PROPS, exclude)
	var res := {"ok": false, "trace": r}
	if not r.hit:
		return res
	var box := builder.box_of(r.collider)
	var n := _snap(r.normal)
	if box.is_empty() or not box.portalable or absf((r.normal as Vector3).dot(n)) < 0.95:
		portal_failed.emit(idx, r.position, r.normal)
		return res
	var up := Vector3.UP
	if absf(n.y) > 0.5:
		var fd: Vector3 = r.dir
		fd.y = 0.0
		if fd.length() < 0.05:
			fd = Vector3(0, 0, -1)
		up = _snap(fd)
	var right := up.cross(n)
	var basis := Basis(right, up, n)
	var xf := _fit(idx, r.position, basis, box)
	if xf == Transform3D():
		portal_failed.emit(idx, r.position, r.normal)
		return res
	place_portal(idx, xf, int(box.body.get_meta("box_index")))
	res.ok = true
	res.xform = xf
	return res

func _fit(idx: int, hit: Vector3, basis: Basis, box: Dictionary) -> Transform3D:
	var aabb: AABB = box.aabb
	var n := basis.z
	var ia := _axis_index(n)
	var iu := _axis_index(basis.x)
	var iv := _axis_index(basis.y)
	var hu := Portal.VW
	var hv := Portal.VH
	var umin := aabb.position[iu] + hu
	var umax := aabb.end[iu] - hu
	var vmin := aabb.position[iv] + hv
	var vmax := aabb.end[iv] - hv
	if umin > umax + 1e-4 or vmin > vmax + 1e-4:
		return Transform3D()
	var plane_c := aabb.end[ia] if n[ia] > 0.0 else aabb.position[ia]
	# wall rifts: if the bottom edge would hang just above the panel's lower edge
	# (usually the floor), drop it down so the rift can be walked into
	if absf(n.y) < 0.5 and basis.y.dot(Vector3.UP) > 0.99 and hit[iv] - vmin < 0.7:
		hit[iv] = vmin
	var offsets: Array = [Vector2.ZERO]
	for ring in range(1, 13):
		var rad := ring * 0.1
		for k in 12:
			var a := TAU * k / 12.0
			offsets.append(Vector2(cos(a), sin(a)) * rad)
	for off: Vector2 in offsets:
		var p := hit
		p[iu] = clampf(hit[iu] + off.x, umin, umax)
		p[iv] = clampf(hit[iv] + off.y, vmin, vmax)
		p[ia] = plane_c
		var xf := Transform3D(basis, p)
		if _valid_spot(idx, xf):
			return xf
	return Transform3D()

func _valid_spot(idx: int, xf: Transform3D) -> bool:
	var other := portals[1 - idx]
	if other.placed:
		var on := other.normal()
		if on.dot(xf.basis.z) > 0.99 and absf(on.dot(xf.origin - other.global_position)) < 0.02:
			var d := other.local_of(xf.origin)
			var ob := other.global_transform.basis
			var ex := absf(xf.basis.x.dot(ob.x)) * Portal.VW + absf(xf.basis.y.dot(ob.x)) * Portal.VH
			var ey := absf(xf.basis.x.dot(ob.y)) * Portal.VW + absf(xf.basis.y.dot(ob.y)) * Portal.VH
			if absf(d.x) < Portal.VW + ex + 0.02 and absf(d.y) < Portal.VH + ey + 0.02:
				return false
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(Portal.HW * 2.0 - 0.04, Portal.HH * 2.0 - 0.04, 0.08)
	q.shape = sh
	q.transform = Transform3D(xf.basis, xf.origin + xf.basis.z * 0.07)
	q.collision_mask = Game.L_WORLD
	q.collide_with_areas = false
	var hits := space.intersect_shape(q, 1)
	return hits.is_empty()

func place_portal(idx: int, xf: Transform3D, box_idx: int) -> void:
	var p := portals[idx]
	p.place(xf, box_idx)
	for st in _state.values():
		st.prev[idx] = NAN
	_relink()
	portal_placed.emit(idx)

func remove_portal(idx: int) -> void:
	portals[idx].remove()
	_relink()

func clear_portals() -> void:
	var had := portals[0].placed or portals[1].placed
	for p in portals:
		p.remove()
	_relink()
	if had:
		portals_cleared.emit()

func _relink() -> void:
	var l := is_linked()
	for p in portals:
		p.linked = l
		if not l:
			p.disable_views()
	_rebuild_tunnels()

func _tunnel_aabb(p: Portal, d0: float, d1: float) -> AABB:
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for c in [Vector3(-Portal.HW, -Portal.HH, d0), Vector3(Portal.HW, Portal.HH, d1), Vector3(-Portal.HW, Portal.HH, d0), Vector3(Portal.HW, -Portal.HH, d1)]:
		var w: Vector3 = p.global_transform * c
		mn = mn.min(w)
		mx = mx.max(w)
	return AABB(mn, mx - mn)

func _rebuild_tunnels() -> void:
	for c in cut_root.get_children():
		c.queue_free()
	for p in portals:
		p.tunnel_bodies.clear()
	if not is_linked():
		return
	var holes := {}
	for p in portals:
		var tun := _tunnel_aabb(p, -TUNNEL_DEPTH, -0.003)
		for i in builder.boxes.size():
			var bx: Dictionary = builder.boxes[i]
			if (bx.aabb as AABB).intersects(tun):
				p.tunnel_bodies.append(bx.body)
				if not holes.has(i):
					holes[i] = []
				var h := _tunnel_aabb(p, -60.0, 60.0)
				# no thin slivers: if the hole nearly reaches an edge of the box, open it
				# all the way (a wall rift at floor level must not leave a lip to trip on)
				var ba: AABB = bx.aabb
				var hmn := h.position
				var hmx := h.end
				var na := _axis_index(p.normal())
				for ax in 3:
					if ax == na:
						continue
					if hmn[ax] - ba.position[ax] < 0.3:
						hmn[ax] = ba.position[ax] - 0.01
					if ba.end[ax] - hmx[ax] < 0.3:
						hmx[ax] = ba.end[ax] + 0.01
				holes[i].append(AABB(hmn, hmx - hmn))
	for i in holes:
		var pieces: Array = [builder.boxes[i].aabb]
		for h: AABB in holes[i]:
			var nxt: Array = []
			for a: AABB in pieces:
				nxt.append_array(LevelBuilder.subtract_aabb(a, h))
			pieces = nxt
		var body := StaticBody3D.new()
		body.collision_layer = Game.L_CUT
		body.collision_mask = 0
		cut_root.add_child(body)
		for a: AABB in pieces:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = a.size
			cs.shape = sh
			cs.position = a.get_center()
			body.add_child(cs)

# ------------------------------------------------------------------ rendering

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vp_size := Vector2i(get_viewport().get_visible_rect().size)
	var depth: int = clampi(int(Game.settings.get("portal_depth", 3)), 1, Portal.MAX_DEPTH)
	for i in 2:
		var p := portals[i]
		var q := portals[1 - i]
		var s := "a" if i == 0 else "b"
		var positions: Array = [FAR, FAR, FAR]
		if p.placed and p.linked:
			positions = p.update_views(cam, transfer(i), q, depth, vp_size)
			var n := q.normal()
			RenderingServer.global_shader_parameter_set("portal_clip_" + s, Vector4(n.x, n.y, n.z, n.dot(q.global_position) + 0.004))
		else:
			p.disable_views()
			RenderingServer.global_shader_parameter_set("portal_clip_" + s, Vector4(0, 1, 0, -100000))
			if p.placed:
				p.mat.set_shader_parameter("levels", 0)
				p.mat.set_shader_parameter("cam0", cam.global_position)
		for k in 3:
			RenderingServer.global_shader_parameter_set("portal_cam_%s%d" % [s, k + 1], positions[k])
