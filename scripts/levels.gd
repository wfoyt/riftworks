class_name Levels
extends RefCounted
## The ten chambers. Each function receives a LevelBuilder and populates it.

const NAMES := [
	"ARRIVAL", "ASCENT", "PAYLOAD", "LEAP OF FAITH", "NULL FIELD",
	"BEAMLINE", "CROSSING", "TWO KEYS", "REFRACTION", "APEX",
]

const B = preload("res://scripts/level_builder.gd")

static var pm: PortalManager

static func build(index: int, b: LevelBuilder, portal_manager: PortalManager) -> void:
	pm = portal_manager
	b.title = "CHAMBER %02d" % (index + 1)
	b.subtitle = NAMES[index] if index < NAMES.size() else "TEST"
	match index:
		0: level_01(b)
		1: level_02(b)
		2: level_03(b)
		3: level_04(b)
		4: level_05(b)
		5: level_06(b)
		6: level_07(b)
		7: level_08(b)
		8: level_09(b)
		9: level_10(b)
		99: test_chamber(b)
		_: level_01(b)

# Common pieces ----------------------------------------------------------------

## Small entry alcove the player starts in (decorative door behind them).
static func entry_alcove(b: LevelBuilder, floor_c: Vector3, yaw_deg: float) -> void:
	b.player_start = floor_c
	b.player_yaw = deg_to_rad(yaw_deg)

## Long ceiling light blades along z at the given x positions, split in runs.
static func ceiling_bars(b: LevelBuilder, xs: Array, z0: float, z1: float, y: float, energy := 18.0, color := Color(0.95, 0.97, 1.0)) -> void:
	var n := maxi(1, ceili((z1 - z0) / 8.0))
	var step := (z1 - z0) / n
	for x: float in xs:
		for i in n:
			b.light_bar(Vector3(x, y - 0.03, z0 + step * i + 0.4), Vector3(x, y - 0.03, z0 + step * (i + 1) - 0.4), Vector3.DOWN, 0.16, energy, color)

## Warm skirting strips along the inside of a rectangular floor area.
static func skirting(b: LevelBuilder, mn: Vector3, mx: Vector3, color := Color(0, 0, 0, 0), energy := 5.0) -> void:
	if color.a == 0.0:
		color = b.mood.get("accent", Color(1.0, 0.9, 0.75))
	var y := mn.y
	b.strip(Vector3(mn.x + 0.02, y, mn.z), Vector3(mn.x + 0.08, y + 0.08, mx.z), color, energy)
	b.strip(Vector3(mx.x - 0.08, y, mn.z), Vector3(mx.x - 0.02, y + 0.08, mx.z), color, energy)
	b.strip(Vector3(mn.x, y, mn.z + 0.02), Vector3(mx.x, y + 0.08, mn.z + 0.08), color, energy)
	b.strip(Vector3(mn.x, y, mx.z - 0.08), Vector3(mx.x, y + 0.08, mx.z - 0.02), color, energy)
	# coloured uplight washing each wall above the strip
	var wy := y + 0.1
	b.wash_light(Vector3(mn.x + 0.12, wy, mn.z + 0.3), Vector3(mn.x + 0.12, wy, mx.z - 0.3), Vector3(-0.35, 1, 0), color)
	b.wash_light(Vector3(mx.x - 0.12, wy, mn.z + 0.3), Vector3(mx.x - 0.12, wy, mx.z - 0.3), Vector3(0.35, 1, 0), color)
	b.wash_light(Vector3(mn.x + 0.3, wy, mn.z + 0.12), Vector3(mx.x - 0.3, wy, mn.z + 0.12), Vector3(0, 1, -0.35), color)
	b.wash_light(Vector3(mn.x + 0.3, wy, mx.z - 0.12), Vector3(mx.x - 0.3, wy, mx.z - 0.12), Vector3(0, 1, 0.35), color)

## Big chamber number + name painted on a wall.
static func chamber_sign(b: LevelBuilder, idx: int, pos: Vector3, normal: Vector3) -> void:
	var accent: Color = b.mood.get("accent", Color(0.85, 0.9, 1.0))
	b.label("%02d" % (idx + 1), pos, normal, 2.2, Color(0.88, 0.9, 0.95), 1.6)
	b.label(NAMES[idx], pos + Vector3.DOWN * 1.0, normal, 0.45, accent.lerp(Color.WHITE, 0.35), 1.6)

## Chasm edge trim lip (decorative) along x at a given z.
static func edge_lip(b: LevelBuilder, x0: float, x1: float, z: float, y: float) -> void:
	b.box(Vector3(x0, y - 0.02, z - 0.1), Vector3(x1, y + 0.06, z + 0.1), B.M_TRIM, false)

## Hole in a wall for an exit door: [u0, u1, v0, v1] centred on u at floor v.
static func door_hole(u: float, v: float) -> Array:
	return [u - 1.0, u + 1.0, v, v + 3.0]

# Test chamber (automation only) -------------------------------------------------
static func test_chamber(b: LevelBuilder) -> void:
	b.mood = {"exposure": 1.0, "fog": 0.002, "ambient": 0.2}
	b.room(Vector3(-10, 0, -10), Vector3(10, 8, 10), {
		"floor": {"mat": B.M_FLOOR, "patches": [[-5, -1, -9, -5, B.M_PFLOOR], [2, 6, -2, 2, B.M_PFLOOR]], "holes": [[4, 9, 5, 9]]},
		"north": {"mat": B.M_METAL, "patches": [[-4, 4, 0, 5, B.M_PANEL]]},
		"east": {"mat": B.M_METAL, "patches": [[-4, 4, 0, 5, B.M_PANEL]]},
		"west": {"mat": B.M_METAL, "patches": [[-8, -3, 0, 5, B.M_PANEL]], "holes": [[4, 6, 0, 3]]},
		"south": B.M_METAL,
	})
	# tall ledge in the north-west corner for the fling test
	b.box(Vector3(-10, 0, -10), Vector3(-7, 6, -7), B.M_CONCRETE)
	# slag pit
	b.box(Vector3(3, -6, 4), Vector3(4, 0, 10), B.M_CONCRETE)
	b.box(Vector3(9, -6, 4), Vector3(10, 0, 10), B.M_CONCRETE)
	b.box(Vector3(4, -6, 4), Vector3(9, 0, 5), B.M_CONCRETE)
	b.box(Vector3(3, -7, 4), Vector3(10, -6, 10), B.M_CONCRETE)
	b.slag(Vector3(4, -6, 5), Vector3(9, -4.5, 9))
	exit_room(b, Vector3(-10, 0, 5), Vector3(-1, 0, 0))
	for x: float in [-5.0, 5.0]:
		b.light_bar(Vector3(x, 7.97, -8), Vector3(x, 7.97, 8), Vector3.DOWN, 0.16, 18.0)
	Cube.create(b, Vector3(6, 0, -6), pm)
	entry_alcove(b, Vector3(0, 0, 6), 0.0)
	b.menu_cam = [Vector3(0, 4, 9), Vector3(0, 1, -5)]

# Chamber 01 ------------------------------------------------------------------
static func level_01(b: LevelBuilder) -> void:
	b.hint = "LEFT CLICK fires a cyan rift, RIGHT CLICK a magenta rift.\nRifts only bond to pale ceramic panels."
	b.mood = {"exposure": 1.0, "fog": 0.0025, "ambient": 0.15, "accent": Color(1.0, 0.86, 0.68)}
	var t := 1.0
	# main hall shell; floor handled separately because of the chasm
	b.room(Vector3(-7, 0, -20), Vector3(7, 9, 6), {
		"floor": {"skip": true},
		"ceiling": {"mat": B.M_CEIL, "holes": [[-3, 3, -11, -5]]},
		"east": {"mat": B.M_METAL, "patches": [[-2.5, 3.5, 0, 4.5, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "patches": [[-3, 3, 0, 5, B.M_PANEL]]},
		"west": {"mat": B.M_METAL, "holes": [[-17, -15, 0, 3]]},
		"south": B.M_CONCRETE,
	}, t)
	# near floor and far floor (terrazzo tops), concrete under-structure
	b.box(Vector3(-8, -1, -4), Vector3(8, 0, 7), B.M_FLOOR)
	b.box(Vector3(-8, -1, -21), Vector3(8, 0, -12), B.M_FLOOR)
	b.box(Vector3(-8, -8, -4), Vector3(8, -1, 7), B.M_CONCRETE)
	b.box(Vector3(-8, -8, -21), Vector3(8, -1, -12), B.M_CONCRETE)
	# chasm walls and bottom
	b.box(Vector3(-8, -8, -12), Vector3(-7, 0, -4), B.M_CONCRETE)
	b.box(Vector3(7, -8, -12), Vector3(8, 0, -4), B.M_CONCRETE)
	b.box(Vector3(-8, -9, -12), Vector3(8, -8, -4), B.M_CONCRETE)
	b.slag(Vector3(-7, -8, -12), Vector3(7, -6.5, -4))
	# trim lips on the chasm edges
	b.box(Vector3(-7, -0.02, -4.15), Vector3(7, 0.06, -3.95), B.M_TRIM, false)
	b.box(Vector3(-7, -0.02, -12.05), Vector3(7, 0.06, -11.85), B.M_TRIM, false)
	# skylight well above the chasm
	b.box(Vector3(-4, 10, -12), Vector3(-3, 13, -4), B.M_CONCRETE)
	b.box(Vector3(3, 10, -12), Vector3(4, 13, -4), B.M_CONCRETE)
	b.box(Vector3(-3, 10, -12), Vector3(3, 13, -11), B.M_CONCRETE)
	b.box(Vector3(-3, 10, -5), Vector3(3, 13, -4), B.M_CONCRETE)
	b.sun(Vector3(0.25, -1.0, -0.3), 3.2)
	b.fog_volume(Vector3(-6, -6, -14), Vector3(6, 12, -3), 0.04, Color(0.96, 0.98, 1.0))
	# exit vestibule
	exit_room(b, Vector3(-7, 0, -16), Vector3(-1, 0, 0))
	# lighting: long ceiling light blades + wall grazers over the rift panels
	for x: float in [-4.8, 4.8]:
		b.light_bar(Vector3(x, 8.97, -2.5), Vector3(x, 8.97, 5.2), Vector3.DOWN, 0.16, 18.0)
		b.light_bar(Vector3(x, 8.97, -19.4), Vector3(x, 8.97, -12.6), Vector3.DOWN, 0.16, 18.0)
	b.light_bar(Vector3(-3, 8.97, -19.55), Vector3(3, 8.97, -19.55), Vector3.DOWN, 0.12, 14.0, Color(1.0, 0.96, 0.9))
	b.light_bar(Vector3(6.55, 8.97, -2.5), Vector3(6.55, 8.97, 3.5), Vector3.DOWN, 0.12, 14.0, Color(1.0, 0.96, 0.9))
	for z: float in [-19.0, 5.0]:
		b.strip(Vector3(-6.95, 8.2, z - 0.0), Vector3(6.95, 8.26, z + 0.06), Color(0.7, 0.85, 1.0), 6.0)
	b.strip(Vector3(-6.98, 0.0, -20), Vector3(-6.92, 0.08, -12), Color(1.0, 0.9, 0.75), 5.0)
	b.strip(Vector3(6.92, 0.0, -20), Vector3(6.98, 0.08, -12), Color(1.0, 0.9, 0.75), 5.0)
	b.strip(Vector3(-6.98, 0.0, -4), Vector3(-6.92, 0.08, 6), Color(1.0, 0.9, 0.75), 5.0)
	b.strip(Vector3(6.92, 0.0, -4), Vector3(6.98, 0.08, 6), Color(1.0, 0.9, 0.75), 5.0)
	b.label("01", Vector3(0, 6.6, -20), Vector3(0, 0, 1), 2.2, Color(0.85, 0.9, 1.0), 1.6)
	b.label("ARRIVAL", Vector3(0, 5.6, -20), Vector3(0, 0, 1), 0.45, Color(0.85, 0.9, 1.0), 1.4)
	entry_alcove(b, Vector3(0, 0, 3.5), 0.0)
	b.menu_cam = [Vector3(5.5, 3.2, 4.5), Vector3(-1, 1.5, -14)]
	b.demo = [[Vector3(0, 1.6, 2), Vector3(7, 1.6, 0.5), 0], [Vector3(0, 1.6, 2), Vector3(0, 1.8, -20), 1]]
	b.solution = [
		["pose", Vector3(0, 1.6, 2.5), Vector3(7, 1.2, 0.5)],
		["fire", 0, Vector3(7, 1.2, 0.5)],
		["fire", 1, Vector3(0, 1.2, -20)],
		["walk_to", Vector3(5.6, 0, 0.5)],
		["look", Vector3(7, 1.6, 0.5)],
		["through", 4.0],
		["walk", Vector2(0, -1), 0.5],
		["walk_to", Vector3(-5.2, 0, -16)],
		["look", Vector3(-9, 1.6, -16)],
		["exit", 6.0],
	]

## Exit vestibule behind a door in a chamber wall. door_center: floor-level point
## on the chamber-side face of the wall; out_dir: axis direction away from the chamber.
## requires: logic ids that must all be active for the door to open (empty = auto).
static func exit_room(b: LevelBuilder, door_center: Vector3, out_dir: Vector3, requires: Array = []) -> Node3D:
	var f := out_dir.normalized()
	var r := Vector3.UP.cross(f).normalized()
	var lbox := func(l0: float, l1: float, h0: float, h1: float, f0: float, f1: float, m: int) -> void:
		var a := door_center + r * l0 + Vector3.UP * h0 + f * f0
		var c := door_center + r * l1 + Vector3.UP * h1 + f * f1
		b.box(Vector3(minf(a.x, c.x), minf(a.y, c.y), minf(a.z, c.z)), Vector3(maxf(a.x, c.x), maxf(a.y, c.y), maxf(a.z, c.z)), m)
	lbox.call(-3, 3, -1, 0, 0, 6, B.M_FLOOR)
	lbox.call(-3, 3, 3.4, 4.4, 1, 6, B.M_CEIL)
	lbox.call(-3, -2, 0, 3.4, 1, 6, B.M_METAL)
	lbox.call(2, 3, 0, 3.4, 1, 6, B.M_METAL)
	lbox.call(-3, 3, 0, 3.4, 5, 6, B.M_METAL)
	var back := door_center + f * 5.0
	b.light_panel(door_center + f * 3.0 + Vector3.UP * 3.38, Vector2(1.6, 1.6), Vector3.DOWN, 5.0, Color(0.75, 0.95, 1.0), false, 8.0)
	for side: float in [-1.0, 1.0]:
		var p0 := back - f * 0.06 + r * side * 1.2
		var p1 := back - f * 0.02 + r * side * 1.26 + Vector3.UP * 3.0
		b.strip(Vector3(minf(p0.x, p1.x), p0.y, minf(p0.z, p1.z)), Vector3(maxf(p0.x, p1.x), p1.y, maxf(p0.z, p1.z)), Color(0.55, 0.95, 1.0), 8.0)
	b.label("EXIT", back - f * 0.05 + Vector3.UP * 2.0, -f, 0.55, Color(0.7, 1.0, 0.95), 3.0)
	var door := Door.create(b, door_center + f * 0.5, f, requires)
	var ta := door_center + r * -2 + f * 2.2
	var tc := door_center + r * 2 + Vector3.UP * 3.0 + f * 5.0
	b.exit_trigger(Vector3(minf(ta.x, tc.x), ta.y, minf(ta.z, tc.z)), Vector3(maxf(ta.x, tc.x), tc.y, maxf(ta.z, tc.z)))
	return door

# Chamber 02 — ASCENT ----------------------------------------------------------
# A 5 m ledge blocks the way. Drop into a floor rift, come out high on the wall above it.
static func level_02(b: LevelBuilder) -> void:
	b.hint = "Rifts on floors work too. What goes down one rift comes out of the other."
	b.mood = {"exposure": 1.0, "fog": 0.003, "ambient": 0.15, "accent": Color(1.0, 0.68, 0.36)}
	b.room(Vector3(-8, 0, -16), Vector3(8, 12, 4), {
		"floor": {"mat": B.M_FLOOR, "patches": [[-2, 2, -5, -1, B.M_PFLOOR]]},
		"north": {"mat": B.M_METAL, "patches": [[2, 7, 5, 10, B.M_PANEL]], "holes": [door_hole(-3, 5)]},
		"ceiling": {"mat": B.M_CEIL, "holes": [[-3, 3, -14, -10]]},
		"south": B.M_CONCRETE,
	})
	# the ledge
	b.box(Vector3(-8, 0, -16), Vector3(8, 5, -9), B.M_CONCRETE)
	b.box(Vector3(-8, 5, -16), Vector3(8, 5.02, -9), B.M_FLOOR)
	edge_lip(b, -8, 8, -9, 5.02)
	b.box(Vector3(-8, 4.6, -9.05), Vector3(8, 4.7, -8.95), B.M_TRIM, false)
	b.strip(Vector3(-7.9, 4.62, -9.06), Vector3(7.9, 4.68, -9.0), Color(0.55, 0.9, 1.0), 6.0)
	exit_room(b, Vector3(-3, 5, -16), Vector3(0, 0, -1))
	# skylight shaft over the ledge
	b.box(Vector3(-4, 12, -15), Vector3(-3, 15, -9), B.M_CONCRETE)
	b.box(Vector3(3, 12, -15), Vector3(4, 15, -9), B.M_CONCRETE)
	b.box(Vector3(-3, 12, -15), Vector3(3, 15, -14), B.M_CONCRETE)
	b.box(Vector3(-3, 12, -10), Vector3(3, 15, -9), B.M_CONCRETE)
	b.sun(Vector3(0.55, -1.0, 0.12), 3.0)
	b.fog_volume(Vector3(-6, 4, -16), Vector3(8, 15, -5), 0.035, Color(0.96, 0.98, 1.0))
	ceiling_bars(b, [-5.0, 5.0], -8.5, 3.5, 12.0)
	b.light_bar(Vector3(2, 11.95, -15.55), Vector3(7, 11.95, -15.55), Vector3.DOWN, 0.12, 14.0, Color(1.0, 0.96, 0.9))
	b.light_bar(Vector3(-2, 0.03, -5.6), Vector3(2, 0.03, -5.6), Vector3.UP, 0.08, 6.0, Color(0.6, 0.9, 1.0), false, 6.0)
	skirting(b, Vector3(-8, 0, -9), Vector3(8, 0, 4))
	chamber_sign(b, 1, Vector3(-4.5, 3.4, -8.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(0, 0, 2), 0.0)
	b.menu_cam = [Vector3(6.5, 3.5, 3.2), Vector3(-1, 4.5, -12)]
	b.demo = [[Vector3(0, 1.6, 2), Vector3(4.5, 8, -16), 0], [Vector3(0, 1.6, 2), Vector3(0, 0, -3), 1]]
	b.solution = [
		["pose", Vector3(0, 1.6, 2), Vector3(4.5, 8, -16)],
		["fire", 1, Vector3(4.5, 8, -16)],
		["fire", 0, Vector3(0, 0, -3)],
		["look", Vector3(0, 1.6, -3)],
		["through", 5.0, 0.6],
		["wait", 1.5],
		["walk_to", Vector3(-3, 5, -13.5)],
		["look", Vector3(-3, 6.6, -17)],
		["exit", 6.0],
	]

# Chamber 03 — PAYLOAD ---------------------------------------------------------
# The cube sits on a mezzanine; the button is on the floor below.
static func level_03(b: LevelBuilder) -> void:
	b.hint = "Press E to pick up and drop objects. Objects travel through rifts with you."
	b.mood = {"exposure": 1.0, "fog": 0.003, "ambient": 0.15, "accent": Color(0.45, 1.0, 0.8)}
	b.room(Vector3(-9, 0, -16), Vector3(9, 9, 4), {
		"floor": B.M_FLOOR,
		"west": {"mat": B.M_METAL, "patches": [[-8, -2, 0, 4.5, B.M_PANEL]]},
		"east": {"mat": B.M_METAL, "patches": [[-11, -5, 4, 8.5, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, 0)]},
		"south": B.M_CONCRETE,
	})
	b.box(Vector3(5, 0, -12), Vector3(9, 4, -4), B.M_CONCRETE)
	b.box(Vector3(5, 4, -12), Vector3(9, 4.02, -4), B.M_FLOOR)
	b.box(Vector3(4.95, 3.6, -12), Vector3(5.05, 3.7, -4), B.M_TRIM, false)
	b.strip(Vector3(4.94, 3.62, -11.9), Vector3(4.98, 3.68, -4.1), Color(0.55, 0.9, 1.0), 6.0)
	Cube.create(b, Vector3(6.2, 4.02, -10.6), pm)
	var btn := FloorButton.create(b, Vector3(-3, 0, -10), "b1")
	IndicatorWire.create(b, [Vector3(-3, 0.01, -9.0), Vector3(-3, 0.01, -14.5), Vector3(-1.2, 0.01, -14.5), Vector3(-1.2, 0.01, -15.9)], "b1")
	exit_room(b, Vector3(0, 0, -16), Vector3(0, 0, -1), ["b1"])
	ceiling_bars(b, [-5.5, 2.5], -15, 3.5, 9.0)
	b.light_bar(Vector3(8.55, 8.95, -11), Vector3(8.55, 8.95, -5), Vector3.DOWN, 0.12, 16.0, Color(1.0, 0.96, 0.9))
	b.light_bar(Vector3(-8.55, 8.95, -8), Vector3(-8.55, 8.95, -2), Vector3.DOWN, 0.12, 16.0, Color(1.0, 0.96, 0.9))
	b.spot(Vector3(-3, 8.8, -10), Vector3(-3, 0, -10), Color(1.0, 0.85, 0.65), 6.0, 12.0, 22.0)
	skirting(b, Vector3(-9, 0, -16), Vector3(5, 0, 4))
	chamber_sign(b, 2, Vector3(-5, 6.5, -15.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(-2, 0, 2), 0.0)
	b.menu_cam = [Vector3(-7, 3.0, 2.5), Vector3(4, 3.0, -10)]
	b.demo = [[Vector3(-6, 1.6, -8), Vector3(9, 5.5, -8), 0], [Vector3(0, 1.6, 0), Vector3(-9, 1.2, -5), 1]]
	b.solution = [
		["pose", Vector3(-6, 1.6, -8), Vector3(9, 5.5, -8)],
		["fire", 0, Vector3(9, 5.5, -8)],
		["fire", 1, Vector3(-9, 1.2, -5)],
		["walk_to", Vector3(-7.4, 0, -5)],
		["look", Vector3(-9, 1.6, -5)],
		["through", 4.0],
		["wait", 0.6],
		["walk_to", Vector3(7.6, 4, -9.3)],
		["look", Vector3(6.2, 4.33, -10.6)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(-1.4, 0, -10), 8.0],
		["wait", 0.5],
		["look", Vector3(-3, 0.3, -10)],
		["wait", 0.6],
		["interact"],
		["active", "b1", 3.0],
		["walk_to", Vector3(0, 0, -13.8)],
		["look", Vector3(0, 1.6, -17)],
		["exit", 6.0],
	]

# Chamber 04 — LEAP OF FAITH ---------------------------------------------------
# Speedy thing goes in, speedy thing comes out: fall from the balcony into a floor rift
# and get flung out of the plinth across the slag.
static func level_04(b: LevelBuilder) -> void:
	b.hint = "Momentum is conserved through rifts. Fall far enough and you will fly."
	b.mood = {"exposure": 1.0, "fog": 0.0035, "ambient": 0.12, "accent": Color(1.0, 0.5, 0.22)}
	b.room(Vector3(-8, -8, -30), Vector3(8, 14, 10), {
		"floor": {"skip": true},
		"south": {"mat": B.M_METAL, "patches": [[-4, 4, 7, 12, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, -4.5)]},
		"ceiling": {"mat": B.M_CEIL, "holes": [[-3, 3, -12, -6]]},
	})
	# near floor and balcony
	b.box(Vector3(-9, -8, -6), Vector3(9, -1, 10), B.M_CONCRETE)
	b.plane(1, 0, 1, -9, 9, -6, 5, B.M_FLOOR, 1.0, [[-1.5, 1.5, 0.5, 4.5, B.M_PFLOOR]])
	b.box(Vector3(-9, 0, 5), Vector3(9, 7, 10), B.M_CONCRETE)
	b.box(Vector3(-9, 7, 5), Vector3(9, 7.02, 10), B.M_FLOOR)
	b.box(Vector3(-8, 6.6, 4.95), Vector3(8, 6.7, 5.05), B.M_TRIM, false)
	b.strip(Vector3(-7.9, 6.62, 4.94), Vector3(7.9, 6.68, 4.98), Color(0.55, 0.9, 1.0), 6.0)
	# plinth with the launch face (north side)
	b.box(Vector3(-3, 0, -2), Vector3(3, 4.5, 0), B.M_METAL)
	b.box(Vector3(-2.5, 0, -2.02), Vector3(2.5, 4.5, -2), B.M_PANEL)
	# chasm, slag and far ledge
	b.box(Vector3(-9, -9, -13), Vector3(9, -8, -6), B.M_CONCRETE)
	b.slag(Vector3(-8, -8, -13), Vector3(8, -6.5, -6))
	b.box(Vector3(-9, -9, -31), Vector3(9, -4.5, -13), B.M_CONCRETE)
	b.box(Vector3(-9, -4.5, -31), Vector3(9, -4.48, -13), B.M_FLOOR)
	edge_lip(b, -8, 8, -6, 0)
	edge_lip(b, -8, 8, -13, -4.48)
	exit_room(b, Vector3(0, -4.5, -30), Vector3(0, 0, -1))
	# skylight and sun shaft over the chasm
	b.box(Vector3(-4, 14, -13), Vector3(-3, 17, -5), B.M_CONCRETE)
	b.box(Vector3(3, 14, -13), Vector3(4, 17, -5), B.M_CONCRETE)
	b.box(Vector3(-3, 14, -13), Vector3(3, 17, -12), B.M_CONCRETE)
	b.box(Vector3(-3, 14, -6), Vector3(3, 17, -5), B.M_CONCRETE)
	b.sun(Vector3(-0.2, -1.0, 0.35), 3.4)
	b.fog_volume(Vector3(-7, -7, -14), Vector3(7, 17, -1), 0.04, Color(0.96, 0.98, 1.0))
	ceiling_bars(b, [-5.0, 5.0], -28.5, 8.5, 14.0, 20.0)
	b.light_bar(Vector3(-4, 13.95, 9.55), Vector3(4, 13.95, 9.55), Vector3.DOWN, 0.12, 14.0, Color(1.0, 0.96, 0.9))
	skirting(b, Vector3(-8, 0, -6), Vector3(8, 0, 5))
	skirting(b, Vector3(-8, -4.48, -30), Vector3(8, -4.48, -13))
	chamber_sign(b, 3, Vector3(-4.5, 4.2, 4.98), Vector3(0, 0, -1))
	entry_alcove(b, Vector3(4.5, 0, -4.8), 180.0)
	b.menu_cam = [Vector3(6.5, 9.5, 8.5), Vector3(-1, -2, -16)]
	b.demo = [[Vector3(4.5, 1.6, -4.5), Vector3(0, 1.2, -2), 1], [Vector3(0, 8.6, 5.42), Vector3(0, 0, 1.62), 0]]
	b.solution = [
		["pose", Vector3(4.5, 1.6, -4.5), Vector3(0, 1.2, -2)],
		["fire", 1, Vector3(0, 1.2, -2)],
		["fire", 0, Vector3(0, 11.5, 10)],
		["walk_to", Vector3(0, 0, -3.7)],
		["look", Vector3(0, 1.4, -2)],
		["through", 4.0],
		["wait", 1.5],
		["walk_to", Vector3(0, 7, 5.42)],
		["fire", 0, Vector3(0, 0, 1.62)],
		["look", Vector3(0, 8.6, -3)],
		["through", 4.0, 0.6],
		["wait", 2.5],
		["walk_to", Vector3(0, -4.5, -27.5), 8.0],
		["look", Vector3(0, -2.9, -31)],
		["exit", 6.0],
	]

# Chamber 05 — NULL FIELD ------------------------------------------------------
# The field dissolves anything carried through it. Take the cube around it instead.
static func level_05(b: LevelBuilder) -> void:
	b.hint = "Null fields erase your rifts and dissolve objects. Rifts are not fields."
	b.mood = {"exposure": 1.0, "fog": 0.003, "ambient": 0.15, "accent": Color(0.62, 0.66, 1.0)}
	b.room(Vector3(-9, 0, -20), Vector3(9, 8, 4), {
		"floor": B.M_FLOOR,
		"west": {"mat": B.M_METAL, "patches": [[-6, 0, 0, 4.5, B.M_PANEL]]},
		"east": {"mat": B.M_METAL, "patches": [[-17, -11, 0, 4.5, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(-4, 0)]},
		"south": B.M_CONCRETE,
	})
	NullField.create(b, Vector3(-9, 0, -8.1), Vector3(9, 8, -7.9), pm)
	dispenser(b, Vector3(-3, 0, -2))
	Cube.create(b, Vector3(-3, 0, -2), pm)
	FloorButton.create(b, Vector3(3, 0, -15), "b1")
	IndicatorWire.create(b, [Vector3(3, 0.01, -16.0), Vector3(3, 0.01, -18.5), Vector3(-4, 0.01, -18.5), Vector3(-4, 0.01, -19.9)], "b1")
	exit_room(b, Vector3(-4, 0, -20), Vector3(0, 0, -1), ["b1"])
	ceiling_bars(b, [-5.0, 5.0], -19.5, 3.5, 8.0)
	skirting(b, Vector3(-9, 0, -20), Vector3(9, 0, 4))
	chamber_sign(b, 4, Vector3(5, 5.5, -19.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(-1, 0, 1.2), 0.0)
	b.menu_cam = [Vector3(7, 3.2, 3), Vector3(-2, 1.5, -12)]
	b.demo = [[Vector3(0, 1.6, 0), Vector3(-9, 1.2, -3), 0], [Vector3(0, 1.6, 0), Vector3(9, 1.2, -14), 1]]
	b.solution = [
		["pose", Vector3(0, 1.6, 0), Vector3(-9, 1.2, -3)],
		["fire", 0, Vector3(-9, 1.2, -3)],
		["fire", 1, Vector3(9, 1.2, -14)],
		["walk_to", Vector3(-1.6, 0, -1.2)],
		["look", Vector3(-3, 0.33, -2)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(-7.4, 0, -3)],
		["look", Vector3(-9, 1.6, -3)],
		["through", 4.0],
		["walk", Vector2(0, -1), 0.4],
		["walk_to", Vector3(4.5, 0, -15), 8.0],
		["look", Vector3(3, 0.3, -15)],
		["wait", 0.6],
		["interact"],
		["active", "b1", 3.0],
		["walk_to", Vector3(4.8, 0, -17.6)],
		["walk_to", Vector3(-4, 0, -17.8)],
		["look", Vector3(-4, 1.6, -21)],
		["exit", 6.0],
	]

# Chamber 06 — BEAMLINE --------------------------------------------------------
static func level_06(b: LevelBuilder) -> void:
	b.hint = "Thermal beams pass through rifts. Feed the receiver; do not stand in the beam."
	b.mood = {"exposure": 1.0, "fog": 0.004, "ambient": 0.14, "accent": Color(1.0, 0.3, 0.26)}
	b.room(Vector3(-8, 0, -18), Vector3(8, 8, 4), {
		"floor": B.M_FLOOR,
		"east": {"mat": B.M_METAL, "patches": [[-7, -1, 0, 5, B.M_PANEL]]},
		"south": {"mat": B.M_METAL, "patches": [[-3, 3, 0, 5, B.M_PANEL]]},
		"west": {"mat": B.M_METAL, "holes": [door_hole(-14, 0)]},
		"north": B.M_METAL,
	})
	Laser.create(b, Vector3(-8, 2.4, -4), Vector3(1, 0, 0), pm)
	LaserReceiver.create(b, Vector3(0, 2.4, -18), Vector3(0, 0, 1), "r1")
	IndicatorWire.create(b, [Vector3(-0.7, 1.6, -17.95), Vector3(-6.5, 1.6, -17.95), Vector3(-6.5, 0.01, -17.95), Vector3(-6.5, 0.01, -15.6), Vector3(-7.95, 0.01, -15.6)], "r1")
	exit_room(b, Vector3(-8, 0, -14), Vector3(-1, 0, 0), ["r1"])
	ceiling_bars(b, [-4.5, 4.5], -17.5, 3.5, 8.0)
	skirting(b, Vector3(-8, 0, -18), Vector3(8, 0, 4))
	chamber_sign(b, 5, Vector3(4.5, 5.6, -17.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(0, 0, 1), 0.0)
	b.menu_cam = [Vector3(-6.5, 3.4, 3), Vector3(2, 2, -12)]
	b.demo = [[Vector3(0, 1.6, 0), Vector3(8, 2.4, -4), 0], [Vector3(0, 1.6, 0), Vector3(0, 2.4, 4), 1]]
	b.solution = [
		["pose", Vector3(0, 1.6, 0), Vector3(8, 2.4, -4)],
		["fire", 0, Vector3(8, 2.4, -4)],
		["fire", 1, Vector3(0, 2.4, 4)],
		["active", "r1", 3.0],
		["walk_to", Vector3(-6.2, 0, -14)],
		["look", Vector3(-9, 1.6, -14)],
		["exit", 6.0],
	]

# Chamber 07 — CROSSING --------------------------------------------------------
static func level_07(b: LevelBuilder) -> void:
	b.hint = "Ride the shuttle. Look for ceramic where you need to be."
	b.mood = {"exposure": 1.0, "fog": 0.0035, "ambient": 0.12, "accent": Color(0.25, 0.85, 1.0)}
	b.room(Vector3(-8, -6, -34), Vector3(8, 12, 4), {
		"floor": {"skip": true},
		"east": {"mat": B.M_METAL, "patches": [[-33, -27, 5, 9.5, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, 5)]},
		"south": B.M_CONCRETE,
	})
	b.box(Vector3(-9, -7, -4), Vector3(9, 0, 5), B.M_CONCRETE)
	b.box(Vector3(-9, 0, -4), Vector3(9, 0.02, 5), B.M_FLOOR)
	b.box(Vector3(-9, -7, -35), Vector3(9, 5, -26), B.M_CONCRETE)
	b.box(Vector3(-9, 5, -35), Vector3(9, 5.02, -26), B.M_FLOOR)
	b.box(Vector3(-3, 0, -26.02), Vector3(3, 4.5, -26), B.M_PANEL)
	b.box(Vector3(-9, -8, -26), Vector3(9, -7, -4), B.M_CONCRETE)
	b.slag(Vector3(-8, -7, -26), Vector3(8, -5.5, -4))
	edge_lip(b, -8, 8, -4, 0.02)
	edge_lip(b, -8, 8, -26, 5.02)
	var plat := MovingPlatform.create(b, Vector3(0, 0, -5.6), Vector3(0, 0, -24.4), Vector3(3, 0.4, 3), 2.6)
	plat.dwell = 2.4
	exit_room(b, Vector3(0, 5, -34), Vector3(0, 0, -1))
	ceiling_bars(b, [-5.0, 5.0], -33.5, 3.5, 12.0, 20.0)
	b.light_bar(Vector3(7.55, 11.95, -33), Vector3(7.55, 11.95, -27), Vector3.DOWN, 0.12, 16.0, Color(1.0, 0.96, 0.9))
	b.light_bar(Vector3(-3, 6.2, -25.95), Vector3(3, 6.2, -25.95), Vector3(0, 0, 1), 0.1, 10.0, Color(1.0, 0.96, 0.9), false, 10.0)
	skirting(b, Vector3(-8, 0.02, -4), Vector3(8, 0.02, 4))
	chamber_sign(b, 6, Vector3(-4.8, 9.6, -26.02 - 7.97), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(0, 0, 1.5), 0.0)
	b.menu_cam = [Vector3(6, 5, 3), Vector3(-1, 0, -20)]
	b.demo = [[Vector3(0, 1.6, -2), Vector3(8, 6.5, -30), 0], [Vector3(0, 1.6, -2), Vector3(0, 1.2, -26), 1]]
	b.solution = [
		["pose", Vector3(0, 1.6, -2), Vector3(8, 6.5, -30)],
		["fire", 0, Vector3(8, 6.5, -30)],
		["fire", 1, Vector3(0, 1.2, -26)],
		["until", func() -> bool: return plat.at_end(0, 1.6), 20.0],
		["walk_to", Vector3(0, 0, -5.6), 3.0],
		["wait", 0.3],
		["until", func() -> bool: return plat.at_end(1, 1.6), 20.0],
		["look", Vector3(0, 1.4, -26)],
		["through", 2.0],
		["walk", Vector2(0, -1), 0.4],
		["walk_to", Vector3(0, 5, -31.6)],
		["look", Vector3(0, 6.6, -35)],
		["exit", 6.0],
	]

# Chamber 08 — TWO KEYS --------------------------------------------------------
static func level_08(b: LevelBuilder) -> void:
	b.hint = "Two plates, two cubes. One of them is marooned."
	b.mood = {"exposure": 1.0, "fog": 0.0035, "ambient": 0.13, "accent": Color(1.0, 0.78, 0.38)}
	b.room(Vector3(-10, -6, -26), Vector3(10, 10, 4), {
		"floor": {"skip": true},
		"west": {"mat": B.M_METAL, "patches": [[-6, 0, 0, 4.5, B.M_PANEL]]},
		"east": {"mat": B.M_METAL, "patches": [[-24, -18, 0, 4.5, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, 0)]},
		"south": B.M_CONCRETE,
	})
	b.box(Vector3(-11, -7, -8), Vector3(11, 0, 5), B.M_CONCRETE)
	b.box(Vector3(-11, 0, -8), Vector3(11, 0.02, 5), B.M_FLOOR)
	b.box(Vector3(-11, -7, -27), Vector3(11, 0, -16), B.M_CONCRETE)
	b.box(Vector3(-11, 0, -27), Vector3(11, 0.02, -16), B.M_FLOOR)
	b.box(Vector3(-11, -8, -16), Vector3(11, -7, -8), B.M_CONCRETE)
	b.slag(Vector3(-10, -7, -16), Vector3(10, -5.5, -8))
	# island with a ceramic pillar
	b.box(Vector3(-3, -7, -14), Vector3(3, 0, -10), B.M_CONCRETE)
	b.box(Vector3(-3, 0, -14), Vector3(3, 0.02, -10), B.M_FLOOR)
	b.box(Vector3(-2, 0.02, -11), Vector3(2, 4, -10), B.M_PANEL)
	edge_lip(b, -10, 10, -8, 0.02)
	edge_lip(b, -10, 10, -16, 0.02)
	Cube.create(b, Vector3(-5, 0.02, 0), pm)
	Cube.create(b, Vector3(-2, 0.02, -13), pm)
	FloorButton.create(b, Vector3(-5, 0.02, -21), "b1")
	FloorButton.create(b, Vector3(5, 0.02, -21), "b2")
	IndicatorWire.create(b, [Vector3(-5, 0.03, -22), Vector3(-5, 0.03, -24.5), Vector3(-0.6, 0.03, -24.5), Vector3(-0.6, 0.03, -25.9)], "b1")
	IndicatorWire.create(b, [Vector3(5, 0.03, -22), Vector3(5, 0.03, -24.5), Vector3(0.6, 0.03, -24.5), Vector3(0.6, 0.03, -25.9)], "b2")
	exit_room(b, Vector3(0, 0, -26), Vector3(0, 0, -1), ["b1", "b2"])
	ceiling_bars(b, [-6.0, 6.0], -25.5, 3.5, 10.0, 20.0)
	b.spot(Vector3(0, 9.8, -12), Vector3(0, 0, -12), Color(1.0, 0.85, 0.65), 7.0, 14.0, 20.0)
	skirting(b, Vector3(-10, 0.02, -8), Vector3(10, 0.02, 4))
	skirting(b, Vector3(-10, 0.02, -26), Vector3(10, 0.02, -16))
	chamber_sign(b, 7, Vector3(-6, 7.4, -25.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(-3, 0.02, 2.2), 0.0)
	b.menu_cam = [Vector3(8, 4, 3), Vector3(-2, 0, -14)]
	b.demo = [[Vector3(-4, 1.6, 1.2), Vector3(-10, 1.2, -3), 0], [Vector3(-4, 1.6, 1.2), Vector3(10, 1.2, -21), 1]]
	b.solution = [
		["pose", Vector3(-4, 1.6, 1.2), Vector3(-10, 1.2, -3)],
		["fire", 0, Vector3(-10, 1.2, -3)],
		["fire", 1, Vector3(10, 1.2, -21)],
		["look", Vector3(-5, 0.35, 0)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(-8.4, 0, -3)],
		["look", Vector3(-10, 1.6, -3)],
		["through", 4.0],
		["walk", Vector2(0, -1), 0.4],
		["walk_to", Vector3(-3.5, 0, -21), 8.0],
		["look", Vector3(-5, 0.3, -21)],
		["wait", 0.6],
		["interact"],
		["active", "b1", 3.0],
		["walk_to", Vector3(0, 0, -17.2)],
		["fire", 0, Vector3(0, 1.2, -11)],
		["walk_to", Vector3(8.3, 0, -21)],
		["look", Vector3(10, 1.6, -21)],
		["through", 4.0],
		["wait", 0.6],
		["walk_to", Vector3(-0.6, 0, -12.6)],
		["look", Vector3(-2, 0.35, -13)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(0, 0, -12.6)],
		["look", Vector3(0, 1.6, -11)],
		["through", 4.0],
		["walk", Vector2(0, -1), 0.4],
		["walk_to", Vector3(6.5, 0, -21), 8.0],
		["look", Vector3(5, 0.3, -21)],
		["wait", 0.6],
		["interact"],
		["active", "b2", 3.0],
		["walk_to", Vector3(0, 0, -23.8)],
		["look", Vector3(0, 1.6, -27)],
		["exit", 6.0],
	]

# Chamber 09 — REFRACTION ------------------------------------------------------
static func level_09(b: LevelBuilder) -> void:
	b.hint = "A lens cube bends a beam the way it faces. Hold it, turn, let go."
	b.mood = {"exposure": 1.0, "fog": 0.004, "ambient": 0.13, "accent": Color(1.0, 0.4, 0.62)}
	b.room(Vector3(-9, 0, -20), Vector3(9, 9, 4), {
		"floor": B.M_FLOOR,
		"east": {"mat": B.M_METAL, "patches": [[-7, -1, 0, 4.5, B.M_PANEL]]},
		"west": {"mat": B.M_METAL, "patches": [[-16, -10, 4, 9, B.M_PANEL]]},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, 0)]},
		"south": B.M_CONCRETE,
	})
	Laser.create(b, Vector3(-5, 0.45, 4), Vector3(0, 0, -1), pm)
	LaserReceiver.create(b, Vector3(9, 6.0, -13), Vector3(-1, 0, 0), "r1")
	IndicatorWire.create(b, [Vector3(8.95, 5.2, -13), Vector3(8.95, 0.01, -13), Vector3(8.95, 0.01, -18.5), Vector3(1.4, 0.01, -18.5), Vector3(1.4, 0.01, -19.9)], "r1")
	dispenser(b, Vector3(2, 0, -0.5))
	Cube.create(b, Vector3(2, 0, -0.5), pm, true, PI * 0.5)
	exit_room(b, Vector3(0, 0, -20), Vector3(0, 0, -1), ["r1"])
	ceiling_bars(b, [-5.0, 5.0], -19.5, 3.5, 9.0)
	b.light_bar(Vector3(-8.55, 8.95, -16), Vector3(-8.55, 8.95, -10), Vector3.DOWN, 0.12, 16.0, Color(1.0, 0.96, 0.9))
	skirting(b, Vector3(-9, 0, -20), Vector3(9, 0, 4))
	chamber_sign(b, 8, Vector3(-5, 6.2, -19.98), Vector3(0, 0, 1))
	entry_alcove(b, Vector3(1, 0, 2), 0.0)
	b.menu_cam = [Vector3(7, 3.5, 3), Vector3(-3, 2, -12)]
	b.demo = [[Vector3(-6.2, 1.6, -4), Vector3(9, 1.2, -4), 0], [Vector3(-6.2, 1.6, -4), Vector3(-9, 6.8, -13), 1]]
	b.solution = [
		["pose", Vector3(1, 1.6, 1), Vector3(2, 0.33, -0.5)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(-3, 0, -5.5)],
		["walk_to", Vector3(-6.2, 0, -4)],
		["look", Vector3(-5, 0.33, -4)],
		["wait", 1.0],
		["interact"],
		["wait", 0.8],
		["fire", 0, Vector3(9, 1.2, -4)],
		["fire", 1, Vector3(-9, 6.8, -13)],
		["active", "r1", 3.0],
		["walk_to", Vector3(-6.5, 0, -8)],
		["walk_to", Vector3(0, 0, -17.6)],
		["look", Vector3(0, 1.6, -21)],
		["exit", 6.0],
	]

# Chamber 10 — APEX ------------------------------------------------------------
# Bend the beam to wake the lift, set your exit, ride up, then take the long fall.
static func level_10(b: LevelBuilder) -> void:
	b.hint = "Everything you have learned. Mind the drop."
	b.mood = {"exposure": 1.0, "fog": 0.004, "ambient": 0.12, "contrast": 1.08, "accent": Color(1.0, 0.74, 0.45)}
	b.room(Vector3(-10, -12, -44), Vector3(10, 22, 8), {
		"floor": {"skip": true},
		"north": {"mat": B.M_METAL, "holes": [door_hole(0, -6)]},
		"south": B.M_CONCRETE,
		"ceiling": {"mat": B.M_CEIL, "holes": [[-4, 4, -20, -12]]},
	})
	# floor A
	b.box(Vector3(-11, -12, -10), Vector3(11, -1, 8), B.M_CONCRETE)
	b.plane(1, 0, 1, -11, 11, -10, 2, B.M_FLOOR, 1.0, [[-2, 2, -3.6, 1.5, B.M_PFLOOR]])
	# balcony (south, y 12)
	b.box(Vector3(-11, 0, 2), Vector3(11, 12, 8), B.M_CONCRETE)
	b.box(Vector3(-11, 12, 2), Vector3(11, 12.02, 8), B.M_FLOOR)
	b.box(Vector3(-10, 11.6, 1.95), Vector3(10, 11.7, 2.05), B.M_TRIM, false)
	b.strip(Vector3(-9.9, 11.62, 1.94), Vector3(9.9, 11.68, 1.98), Color(0.55, 0.9, 1.0), 6.0)
	# lift shaft cut-out in the balcony front so the lift can rise flush
	# plinth with the launch face
	b.box(Vector3(-3, 0, -6), Vector3(3, 4.5, -4), B.M_METAL)
	b.box(Vector3(-2.5, 0, -6.02), Vector3(2.5, 4.5, -6), B.M_PANEL)
	# chasm and far ledge D
	b.box(Vector3(-11, -13, -22), Vector3(11, -12, -10), B.M_CONCRETE)
	b.slag(Vector3(-10, -12, -22), Vector3(10, -10.5, -10))
	b.box(Vector3(-11, -13, -45), Vector3(11, -6, -22), B.M_CONCRETE)
	b.box(Vector3(-11, -6, -45), Vector3(11, -5.98, -22), B.M_FLOOR)
	edge_lip(b, -10, 10, -10, 0)
	edge_lip(b, -10, 10, -22, -5.98)
	# beam puzzle
	Laser.create(b, Vector3(-6, 0.45, 2), Vector3(0, 0, -1), pm)
	LaserReceiver.create(b, Vector3(10, 0.68, -2.5), Vector3(-1, 0, 0), "r1")
	dispenser(b, Vector3(-4.5, 0, -0.5))
	Cube.create(b, Vector3(-4.5, 0, -0.5), pm, true)
	var lift := MovingPlatform.create(b, Vector3(7.5, 0.0, 0.4), Vector3(7.5, 12.02, 0.4), Vector3(3, 0.4, 3), 2.6)
	lift.active_id = "r1"
	lift.dwell = 2.2
	IndicatorWire.create(b, [Vector3(9.95, 0.9, -2.5), Vector3(9.95, 0.9, -1.2), Vector3(9.95, 11.5, -1.2)], "r1")
	exit_room(b, Vector3(0, -6, -44), Vector3(0, 0, -1), ["r1"])
	# light: skylight shaft over the chasm, tall blades, lift glow
	b.box(Vector3(-5, 22, -21), Vector3(-4, 26, -11), B.M_CONCRETE)
	b.box(Vector3(4, 22, -21), Vector3(5, 26, -11), B.M_CONCRETE)
	b.box(Vector3(-4, 22, -21), Vector3(4, 26, -20), B.M_CONCRETE)
	b.box(Vector3(-4, 22, -12), Vector3(4, 26, -11), B.M_CONCRETE)
	b.sun(Vector3(0.25, -1.0, -0.2), 3.6)
	b.fog_volume(Vector3(-8, -11, -24), Vector3(8, 26, -8), 0.035, Color(0.96, 0.98, 1.0))
	ceiling_bars(b, [-6.5, 6.5], -43.5, 7.5, 22.0, 24.0)
	for z: float in [-30.0, -38.0]:
		b.light_bar(Vector3(-9.6, 4.0, z - 3), Vector3(-9.6, 4.0, z + 3), Vector3(1, 0, 0), 0.12, 12.0, Color(1.0, 0.95, 0.88), false, 14.0)
		b.light_bar(Vector3(9.6, 4.0, z - 3), Vector3(9.6, 4.0, z + 3), Vector3(-1, 0, 0), 0.12, 12.0, Color(1.0, 0.95, 0.88), false, 14.0)
	skirting(b, Vector3(-10, 0, -10), Vector3(10, 0, 2))
	skirting(b, Vector3(-10, -5.98, -44), Vector3(10, -5.98, -22))
	chamber_sign(b, 9, Vector3(-5.5, 3.6, -6.03), Vector3(0, 0, -1))
	entry_alcove(b, Vector3(-3, 0, -1.2), 90.0)
	b.menu_cam = [Vector3(8.5, 15, 7), Vector3(-2, -3, -22)]
	b.demo = [[Vector3(0, 1.6, -8), Vector3(0, 1.2, -6), 1], [Vector3(0, 13.6, 2.4), Vector3(0, 0, -2), 0]]
	b.solution = [
		["pose", Vector3(-3, 1.6, -0.5), Vector3(-4.5, 0.33, -0.5)],
		["interact"],
		["until_held", true, 2.0],
		["walk_to", Vector3(-7.2, 0, -2.5)],
		["look", Vector3(-6, 0.33, -2.5)],
		["wait", 1.0],
		["interact"],
		["wait", 0.8],
		["active", "r1", 3.0],
		["walk_to", Vector3(-4, 0, -8)],
		["walk_to", Vector3(0, 0, -8)],
		["fire", 1, Vector3(0, 1.2, -6)],
		["walk_to", Vector3(4.5, 0, -7.5)],
		["walk_to", Vector3(4.6, 0, -1.2)],
		["until", func() -> bool: return lift.at_end(0, 1.4), 24.0],
		["walk_to", Vector3(7.5, 0, 0.4), 3.0],
		["until", func() -> bool: return lift.at_end(1, 1.4), 24.0],
		["walk_to", Vector3(7.5, 12, 3.6), 3.0],
		["walk_to", Vector3(0, 12, 2.4)],
		["fire", 0, Vector3(0, 0, -2)],
		["look", Vector3(0, 13.6, -6)],
		["through", 5.0, 0.62],
		["wait", 3.0],
		["walk_to", Vector3(0, -6, -41.5), 10.0],
		["look", Vector3(0, -4.4, -45)],
		["exit", 6.0],
	]

## Decorative cube dispenser: a glass tube dropping from the ceiling over `pos`.
static func dispenser(b: LevelBuilder, pos: Vector3) -> void:
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.62
	tm.outer_radius = 0.7
	tm.rings = 40
	tm.ring_segments = 8
	ring.mesh = tm
	ring.position = pos + Vector3(0, 0.03, 0)
	ring.material_override = LevelBuilder.emissive_material(Color(0.5, 0.85, 1.0), 4.0, 1)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.geo.add_child(ring)
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.78
	cm.bottom_radius = 0.82
	cm.height = 0.04
	cm.radial_segments = 40
	base.mesh = cm
	base.position = pos + Vector3(0, 0.0, 0)
	base.material_override = LevelBuilder.material(LevelBuilder.M_TRIM)
	b.geo.add_child(base)
