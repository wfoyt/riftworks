extends Control
## Two-bracket crosshair showing which rifts are open.

var placed := [false, false]
var last := -1
var _flash := [0.0, 0.0]
var _fail := 0.0

func _process(delta: float) -> void:
	for i in 2:
		_flash[i] = maxf(0.0, _flash[i] - delta * 3.0)
	_fail = maxf(0.0, _fail - delta * 3.0)
	queue_redraw()

func flash(i: int) -> void:
	_flash[i] = 1.0
	last = i

func fail() -> void:
	_fail = 1.0

func _draw() -> void:
	var c := size * 0.5
	var s := 1.0 + _fail * 0.25
	draw_circle(c, 1.6, Color(1, 1, 1, 0.85))
	var r := 15.0 * s
	for i in 2:
		var col: Color = Game.COLOR_A if i == 0 else Game.COLOR_B
		var a0 := deg_to_rad(120.0) if i == 0 else deg_to_rad(-60.0)
		var a1 := deg_to_rad(240.0) if i == 0 else deg_to_rad(60.0)
		var fl: float = _flash[i]
		var w := 3.2 if placed[i] else 1.4
		var alpha := 0.95 if placed[i] else 0.45
		draw_arc(c, r + fl * 4.0, a0, a1, 24, Color(col.r, col.g, col.b, alpha), w + fl * 2.0, true)
		if placed[i]:
			draw_arc(c, r + 5.0, a0 + 0.35, a1 - 0.35, 16, Color(col.r, col.g, col.b, 0.35), 1.0, true)
	if _fail > 0.0:
		draw_arc(c, r * 1.6, 0, TAU, 32, Color(1, 0.3, 0.2, _fail * 0.6), 1.5, true)
