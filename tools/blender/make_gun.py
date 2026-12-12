# Builds the RIFTWORKS rift projector viewmodel and exports assets/gun.glb.
# Run: blender -b --factory-startup --python tools/blender/make_gun.py -- <out.glb>
#
# Blender axes: +Y is the barrel direction (becomes Godot -Z), +Z is up.
# Units match the in-game model space (the viewmodel scales the model by 0.42).
# One object per material; the game assigns its own shaders by object name prefix:
#   shell_*, graphite_*, chrome_*, brass_*, glow_*, glass_*, rubber_*
import math
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "gun.glb"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def new_obj(name, bm):
	me = bpy.data.meshes.new(name)
	bm.to_mesh(me)
	bm.free()
	ob = bpy.data.objects.new(name, me)
	scene.collection.objects.link(ob)
	for p in me.polygons:
		p.use_smooth = True
	return ob


def finish(ob, subsurf=0, bevel=0.0, bevel_segments=2, weighted=True):
	bpy.context.view_layer.objects.active = ob
	ob.select_set(True)
	if bevel > 0.0:
		m = ob.modifiers.new("bevel", "BEVEL")
		m.width = bevel
		m.segments = bevel_segments
		m.limit_method = "ANGLE"
		m.angle_limit = math.radians(35)
		m.harden_normals = True
	if subsurf > 0:
		m = ob.modifiers.new("subsurf", "SUBSURF")
		m.levels = subsurf
		m.render_levels = subsurf
	if weighted:
		m = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
		m.keep_sharp = True
	ob.select_set(False)
	return ob


def loft(name, rings, segs=40, cap_front=True, cap_back=True, closed=True):
	"""rings: [(y, rx, rz, cz)] -> smooth lofted tube along +Y with elliptic sections."""
	bm = bmesh.new()
	loops = []
	for (y, rx, rz, cz) in rings:
		loop = []
		for i in range(segs):
			a = 2.0 * math.pi * i / segs
			# superellipse cross-section: slightly squared, reads as machined
			c, s = math.cos(a), math.sin(a)
			e = 0.8
			x = rx * math.copysign(abs(c) ** e, c)
			z = cz + rz * math.copysign(abs(s) ** e, s)
			loop.append(bm.verts.new((x, y, z)))
		loops.append(loop)
	for k in range(len(loops) - 1):
		a, b = loops[k], loops[k + 1]
		for i in range(segs):
			j = (i + 1) % segs
			bm.faces.new((a[i], a[j], b[j], b[i]))
	if cap_back:
		bm.faces.new(list(reversed(loops[0])))
	if cap_front:
		bm.faces.new(loops[-1])
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return new_obj(name, bm)


def cylinder(name, r0, r1, y0, y1, segs=48, z=0.0, x=0.0):
	bm = bmesh.new()
	bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=r0, radius2=r1, depth=abs(y1 - y0))
	# cone is along Z; rotate to Y and move
	bmesh.ops.rotate(bm, verts=bm.verts, matrix=Matrix.Rotation(-math.pi / 2, 3, "X"))
	bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((x, (y0 + y1) * 0.5, z)))
	return new_obj(name, bm)


def box(name, size, loc, rot=(0, 0, 0)):
	bm = bmesh.new()
	bmesh.ops.create_cube(bm, size=1.0)
	bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
	m = Matrix.LocRotScale(Vector(loc), Matrix.Rotation(rot[0], 3, "X") @ Matrix.Rotation(rot[1], 3, "Y") @ Matrix.Rotation(rot[2], 3, "Z"), None)
	bmesh.ops.transform(bm, matrix=m, verts=bm.verts)
	return new_obj(name, bm)


def torus(name, major, minor, y, segs=64, rsegs=16, z=0.0):
	bm = bmesh.new()
	verts = []
	for i in range(segs):
		a = 2 * math.pi * i / segs
		ring = []
		for j in range(rsegs):
			b = 2 * math.pi * j / rsegs
			r = major + minor * math.cos(b)
			ring.append(bm.verts.new((r * math.cos(a), y + minor * math.sin(b), z + r * math.sin(a))))
		verts.append(ring)
	for i in range(segs):
		for j in range(rsegs):
			a, b = verts[i], verts[(i + 1) % segs]
			bm.faces.new((a[j], a[(j + 1) % rsegs], b[(j + 1) % rsegs], b[j]))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return new_obj(name, bm)


def capsule(name, r, length, y, z):
	bm = bmesh.new()
	bmesh.ops.create_uvsphere(bm, u_segments=32, v_segments=16, radius=r)
	half = length * 0.5 - r
	for v in bm.verts:
		if v.co.z > 0.0:
			v.co.z += half
		else:
			v.co.z -= half
	bmesh.ops.rotate(bm, verts=bm.verts, matrix=Matrix.Rotation(-math.pi / 2, 3, "X"))
	bmesh.ops.translate(bm, verts=bm.verts, vec=Vector((0, y, z)))
	return new_obj(name, bm)


def blade(name, path, w, t):
	"""A flat curved blade along path [(x, y, z)], width w (tangent to ring), thickness t."""
	bm = bmesh.new()
	rings = []
	for k, p in enumerate(path):
		p = Vector(p)
		nxt = Vector(path[min(k + 1, len(path) - 1)])
		prv = Vector(path[max(k - 1, 0)])
		tang = (nxt - prv).normalized()
		radial = Vector((p.x, 0.0, p.z)).normalized()
		side = tang.cross(radial).normalized()
		norm = side.cross(tang).normalized()
		taper = 1.0 - 0.45 * (k / (len(path) - 1))
		ring = [
			bm.verts.new(p + side * w * 0.5 * taper + norm * t * 0.5),
			bm.verts.new(p - side * w * 0.5 * taper + norm * t * 0.5),
			bm.verts.new(p - side * w * 0.5 * taper - norm * t * 0.5),
			bm.verts.new(p + side * w * 0.5 * taper - norm * t * 0.5),
		]
		rings.append(ring)
	for k in range(len(rings) - 1):
		a, b = rings[k], rings[k + 1]
		for i in range(4):
			j = (i + 1) % 4
			bm.faces.new((a[i], a[j], b[j], b[i]))
	bm.faces.new(list(reversed(rings[0])))
	bm.faces.new(rings[-1])
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return new_obj(name, bm)


# ------------------------------------------------------------------ body
# ceramic shell: long teardrop-ish body, flattened sides, tapering to the emitter
shell_rings = []
for k in range(15):
	t = k / 14.0
	y = -0.17 + t * 0.37
	bulge = math.sin(math.pi * (0.15 + 0.75 * t))
	rx = 0.050 + 0.020 * bulge - 0.006 * t
	rz = 0.056 + 0.022 * bulge - 0.008 * t
	shell_rings.append((y, rx, rz, -0.004 * t))
finish(loft("shell_body", shell_rings, segs=48), subsurf=2)

# graphite saddle along the top (the core sits in it) and a belly plate
finish(box("graphite_saddle", (0.046, 0.25, 0.03), (0, 0.0, 0.066)), bevel=0.008, bevel_segments=3)
finish(box("graphite_belly", (0.07, 0.2, 0.02), (0, 0.03, -0.072)), bevel=0.007, bevel_segments=3)
# side rails with glowing slits
for s in (-1, 1):
	finish(box("graphite_rail_%d" % (s + 1), (0.012, 0.24, 0.034), (s * 0.072, 0.02, 0.0)), bevel=0.004, bevel_segments=2)
	finish(box("glow_slit_%d" % (s + 1), (0.004, 0.2, 0.006), (s * 0.0785, 0.02, 0.0)), bevel=0.0015, bevel_segments=2)
	for k in range(3):
		finish(box("chrome_bolt_%d_%d" % (s + 1, k), (0.006, 0.012, 0.012), (s * 0.079, -0.07 + k * 0.08, 0.012)), bevel=0.003, bevel_segments=2)

# ------------------------------------------------------------------ core vial on top
capsule("glass_core", 0.024, 0.22, 0.0, 0.098)
capsule("glow_core", 0.010, 0.18, 0.0, 0.098)
for y in (-0.1, 0.1):
	finish(cylinder("brass_core_cap_%d" % int((y + 1) * 10), 0.029, 0.029, y - 0.012, y + 0.012, z=0.098), bevel=0.003)
	finish(box("graphite_clamp_%d" % int((y + 1) * 10), (0.03, 0.018, 0.03), (0, y, 0.078)), bevel=0.005)
# fine brass coil around the vial
turns, n = 9, 360
pts = []
for i in range(n + 1):
	a = 2 * math.pi * turns * i / n
	y = -0.08 + 0.16 * i / n
	pts.append(Vector((math.cos(a) * 0.0265, y, 0.098 + math.sin(a) * 0.0265)))
blade("brass_coil", [tuple(p) for p in pts], 0.003, 0.003)

# ------------------------------------------------------------------ emitter head
finish(cylinder("graphite_collar", 0.074, 0.066, 0.19, 0.245, segs=64), bevel=0.006, bevel_segments=3)
finish(cylinder("chrome_collar_lip", 0.068, 0.07, 0.243, 0.252, segs=64), bevel=0.002)
torus("glow_ring", 0.058, 0.0065, 0.256, segs=72)
finish(cylinder("graphite_throat", 0.05, 0.036, 0.25, 0.3, segs=48), bevel=0.003)
finish(cylinder("chrome_emitter", 0.03, 0.016, 0.29, 0.335, segs=48), bevel=0.003)
capsule("glow_emitter_tip", 0.012, 0.024, 0.338, 0.0)
# three swept crown blades curling forward around the emitter
for k in range(3):
	a0 = math.pi * 0.5 + 2 * math.pi * k / 3
	path = []
	for i in range(14):
		t = i / 13.0
		r = 0.07 + 0.018 * math.sin(math.pi * t * 0.9) - 0.03 * t * t
		y = 0.235 + 0.13 * t
		a = a0 + 0.35 * t
		path.append((math.cos(a) * r, y, math.sin(a) * r))
	finish(blade("brass_blade_%d" % k, path, 0.032, 0.008), subsurf=1)
	tip = path[-1]
	bm = bmesh.new()
	bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=0.0075)
	bmesh.ops.translate(bm, verts=bm.verts, vec=Vector(tip))
	new_obj("glow_blade_tip_%d" % k, bm)

# ------------------------------------------------------------------ rear: heat sink + cap
for k in range(6):
	y = -0.175 - k * 0.011
	r = 0.064 - k * 0.003
	finish(cylinder("graphite_fin_%d" % k, r, r, y - 0.0035, y + 0.0035, segs=48), bevel=0.0015)
finish(cylinder("graphite_rear_core", 0.042, 0.042, -0.25, -0.16, segs=32))
finish(cylinder("chrome_rear_cap", 0.03, 0.044, -0.265, -0.245, segs=48), bevel=0.004, bevel_segments=3)
torus("glow_rear_ring", 0.036, 0.003, -0.253, segs=48)

# ------------------------------------------------------------------ grip
gb = bmesh.new()
bmesh.ops.create_cube(gb, size=1.0)
bmesh.ops.scale(gb, vec=Vector((0.042, 0.06, 0.14)), verts=gb.verts)
for v in gb.verts:
	# taper toward the bottom and lean back
	f = (0.07 - v.co.z) / 0.14
	v.co.x *= 1.0 - 0.15 * f
	v.co.y -= 0.035 * f
bmesh.ops.rotate(gb, verts=gb.verts, matrix=Matrix.Rotation(-0.3, 3, "X"))
bmesh.ops.translate(gb, verts=gb.verts, vec=Vector((0, -0.07, -0.13)))
finish(new_obj("rubber_grip", gb), subsurf=2, bevel=0.012, bevel_segments=2)
# trigger guard
guard = []
for i in range(12):
	t = i / 11.0
	a = math.pi * t
	guard.append((0.0, -0.005 + 0.05 * math.cos(a) * 0.6, -0.085 - 0.045 * math.sin(a)))
finish(blade("graphite_guard", guard, 0.012, 0.008), subsurf=1)
finish(box("chrome_trigger", (0.008, 0.012, 0.035), (0, 0.005, -0.1), (0.3, 0, 0)), bevel=0.003)

# ------------------------------------------------------------------ export
for ob in scene.objects:
	ob.select_set(True)
bpy.context.view_layer.objects.active = scene.objects[0]
bpy.ops.export_scene.gltf(
	filepath=OUT,
	export_format="GLB",
	use_selection=False,
	export_apply=True,
	export_yup=True,
	export_normals=True,
	export_materials="NONE",
)
print("exported", OUT, len(scene.objects), "objects")
