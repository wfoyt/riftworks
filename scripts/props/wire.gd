class_name IndicatorWire
extends Node3D
## Thin glowing line along floors/walls from a switch to what it powers.
## Dim ember red while its logic id is off, bright cyan when on.

var id := ""
var logic: Dictionary
var mat: ShaderMaterial
var _on := 0.0

static func create(b: LevelBuilder, points: Array, logic_id: String) -> IndicatorWire:
	var w := IndicatorWire.new()
	w.id = logic_id
	w.logic = b.logic
	b.props.add_child(w)
	w._build(points)
	return w

func _build(points: Array) -> void:
	name = "Wire_" + id
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/emissive.gdshader")
	mat.set_shader_parameter("pattern", 1)
	_apply(0.0)
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var c: Vector3 = points[i + 1]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var d := c - a
		var sz := d.abs() + Vector3.ONE * 0.06
		bm.size = sz
		mi.mesh = bm
		mi.position = (a + c) * 0.5
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mi)

func _apply(t: float) -> void:
	var off := Vector3(0.55, 0.1, 0.06)
	var on := Vector3(0.35, 0.9, 1.0)
	mat.set_shader_parameter("color", off.lerp(on, t))
	mat.set_shader_parameter("energy", lerpf(1.4, 5.0, t))

func _process(delta: float) -> void:
	var target := 1.0 if (logic.has(id) and logic[id].active) else 0.0
	if not is_equal_approx(_on, target):
		_on = move_toward(_on, target, delta * 4.0)
		_apply(_on)
