class_name GameUI
extends Node
## HUD, menus, title cards and screen fades.

signal start_level(index: int)
signal resume_requested
signal restart_requested
signal menu_requested

const ACCENT := Color(0.55, 0.9, 1.0)

var post_layer: CanvasLayer
var hud_layer: CanvasLayer
var menu_layer: CanvasLayer
var fade_layer: CanvasLayer
var post_mat: ShaderMaterial
var crosshair: Control
var prompt: Label
var title_box: VBoxContainer
var title_num: Label
var title_name: Label
var hint_label: Label
var fade_rect: ColorRect
var center_msg: Label
var fps_label: Label
var menu_root: Control
var pause_root: Control
var panel_stack: Control
var theme: Theme
var font_light: Font
var font_bold: Font
var in_game := false

func _init() -> void:
	name = "UI"
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	_make_fonts()
	_make_theme()
	post_layer = _layer(0)
	hud_layer = _layer(1)
	menu_layer = _layer(2)
	fade_layer = _layer(10)
	var pr := ColorRect.new()
	pr.set_anchors_preset(Control.PRESET_FULL_RECT)
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_mat = ShaderMaterial.new()
	post_mat.shader = load("res://shaders/post.gdshader")
	pr.material = post_mat
	post_layer.add_child(pr)
	_build_hud()
	fade_rect = ColorRect.new()
	fade_rect.color = Color(0, 0, 0, 1)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade_rect)
	center_msg = _label("", font_light, 44, Color(1, 1, 1, 0))
	center_msg.set_anchors_preset(Control.PRESET_CENTER)
	center_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_msg.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center_msg.grow_vertical = Control.GROW_DIRECTION_BOTH
	fade_layer.add_child(center_msg)

func _layer(l: int) -> CanvasLayer:
	var c := CanvasLayer.new()
	c.layer = l
	add_child(c)
	return c

func _make_fonts() -> void:
	var names := PackedStringArray(["Adwaita Sans", "Cantarell", "Inter", "Noto Sans", "DejaVu Sans"])
	var fl := SystemFont.new()
	fl.font_names = names
	fl.font_weight = 300
	fl.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	var fb := SystemFont.new()
	fb.font_names = names
	fb.font_weight = 600
	font_light = fl
	font_bold = fb
	Game.set_meta("font_bold", fb)

func _make_theme() -> void:
	theme = Theme.new()
	theme.default_font = font_light
	theme.default_font_size = 22
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.0)
	sb.border_color = Color(1, 1, 1, 0.0)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	var hv := sb.duplicate() as StyleBoxFlat
	hv.bg_color = Color(0.55, 0.9, 1.0, 0.12)
	hv.border_color = ACCENT
	hv.border_width_left = 3
	var pr := hv.duplicate() as StyleBoxFlat
	pr.bg_color = Color(0.55, 0.9, 1.0, 0.25)
	for st in ["normal", "disabled"]:
		theme.set_stylebox(st, "Button", sb)
	theme.set_stylebox("hover", "Button", hv)
	theme.set_stylebox("pressed", "Button", pr)
	theme.set_stylebox("focus", "Button", hv)
	theme.set_color("font_color", "Button", Color(0.86, 0.9, 0.95))
	theme.set_color("font_hover_color", "Button", Color(1, 1, 1))
	theme.set_color("font_disabled_color", "Button", Color(0.5, 0.52, 0.56, 0.6))
	theme.set_color("font_focus_color", "Button", Color(1, 1, 1))
	theme.set_font_size("font_size", "Button", 24)
	theme.set_color("font_color", "Label", Color(0.86, 0.9, 0.95))
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.03, 0.04, 0.06, 0.82)
	panel.border_color = Color(0.55, 0.9, 1.0, 0.25)
	panel.border_width_left = 1
	panel.content_margin_left = 30
	panel.content_margin_right = 30
	panel.content_margin_top = 24
	panel.content_margin_bottom = 24
	theme.set_stylebox("panel", "PanelContainer", panel)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = ACCENT
	grabber.content_margin_top = 2
	grabber.content_margin_bottom = 2
	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color(1, 1, 1, 0.15)
	slider_bg.content_margin_top = 2
	slider_bg.content_margin_bottom = 2
	theme.set_stylebox("slider", "HSlider", slider_bg)
	theme.set_stylebox("grabber_area", "HSlider", grabber)
	theme.set_stylebox("grabber_area_highlight", "HSlider", grabber)

func _label(text: String, font: Font, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# ------------------------------------------------------------------ HUD

func _build_hud() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)
	crosshair = Control.new()
	crosshair.set_script(load("res://scripts/ui/crosshair.gd"))
	crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)
	prompt = _label("", font_bold, 18, Color(1, 1, 1, 0.85))
	prompt.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	prompt.offset_top = 40
	prompt.offset_bottom = 70
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(prompt)
	title_box = VBoxContainer.new()
	title_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title_box.offset_top = 90
	title_box.offset_bottom = 250
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.modulate.a = 0.0
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title_box)
	title_num = _label("", font_light, 26, Color(0.75, 0.88, 1.0))
	title_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_name = _label("", font_light, 64, Color(1, 1, 1))
	title_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var line := ColorRect.new()
	line.color = Color(0.55, 0.9, 1.0, 0.7)
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	line.custom_minimum_size.x = 260
	title_box.add_child(title_num)
	title_box.add_child(title_name)
	title_box.add_child(line)
	hint_label = _label("", font_light, 20, Color(0.9, 0.95, 1.0))
	hint_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint_label.position = Vector2(48, -150)
	hint_label.size = Vector2(900, 110)
	hint_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint_label.modulate.a = 0.0
	root.add_child(hint_label)
	fps_label = _label("", font_bold, 14, Color(1, 1, 1, 0.5))
	fps_label.position = Vector2(12, 8)
	fps_label.visible = false
	root.add_child(fps_label)

func set_hud_visible(v: bool) -> void:
	hud_layer.visible = v

func show_title(num: String, title: String, hint: String) -> void:
	title_num.text = _spaced(num)
	title_name.text = _spaced(title)
	var tw := create_tween()
	title_box.modulate.a = 0.0
	tw.tween_interval(0.4)
	tw.tween_property(title_box, "modulate:a", 1.0, 0.8)
	tw.tween_interval(2.6)
	tw.tween_property(title_box, "modulate:a", 0.0, 1.2)
	hint_label.text = hint
	var th := create_tween()
	hint_label.modulate.a = 0.0
	if hint != "":
		th.tween_interval(1.5)
		th.tween_property(hint_label, "modulate:a", 1.0, 0.8)
		th.tween_interval(9.0)
		th.tween_property(hint_label, "modulate:a", 0.0, 1.5)

static func _spaced(s: String) -> String:
	var out := ""
	for i in s.length():
		out += s[i]
		if i < s.length() - 1:
			out += " " if s[i] != " " else "  "
	return out

func fade(to_alpha: float, time: float, col := Color(0, 0, 0)) -> Tween:
	var tw := create_tween()
	fade_rect.color = Color(col.r, col.g, col.b, fade_rect.color.a)
	tw.tween_property(fade_rect, "color:a", to_alpha, time)
	return tw

func flash_message(text: String, time := 2.0) -> void:
	center_msg.text = _spaced(text)
	var tw := create_tween()
	tw.tween_property(center_msg, "modulate:a", 1.0, 0.4).from(0.0)
	center_msg.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	tw.tween_interval(time)
	tw.tween_property(center_msg, "modulate:a", 0.0, 0.6)

func _process(_delta: float) -> void:
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		fps_label.visible = not fps_label.visible

# ------------------------------------------------------------------ menus

func _clear_menu() -> void:
	for c in menu_layer.get_children():
		c.queue_free()
	menu_root = null
	pause_root = null

func _button(parent: Control, text: String, cb: Callable, enabled := true) -> Button:
	var b := Button.new()
	b.text = _spaced(text)
	b.theme = theme
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not enabled
	b.custom_minimum_size = Vector2(360, 46)
	b.pressed.connect(func() -> void:
		Sfx.play("ui_click", -6.0)
		cb.call())
	b.mouse_entered.connect(func() -> void: Sfx.play("ui_hover", -16.0))
	parent.add_child(b)
	return b

func show_main_menu() -> void:
	in_game = false
	_clear_menu()
	set_hud_visible(false)
	menu_root = Control.new()
	menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.theme = theme
	menu_layer.add_child(menu_root)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gm := ShaderMaterial.new()
	var gs := Shader.new()
	gs.code = "shader_type canvas_item;\nvoid fragment(){ float a = smoothstep(0.75, 0.0, UV.x) * 0.85; COLOR = vec4(0.0, 0.01, 0.02, a); }"
	gm.shader = gs
	shade.material = gm
	menu_root.add_child(shade)
	var col := VBoxContainer.new()
	col.position = Vector2(110, 150)
	col.add_theme_constant_override("separation", 6)
	menu_root.add_child(col)
	var t := _label("RIFTWORKS", font_light, 96, Color(1, 1, 1))
	t.text = _spaced("RIFTWORKS")
	col.add_child(t)
	var sub := _label(_spaced("A STUDY IN IMPOSSIBLE GEOMETRY"), font_bold, 15, Color(0.55, 0.9, 1.0, 0.9))
	col.add_child(sub)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 60)
	col.add_child(sp)
	panel_stack = VBoxContainer.new()
	panel_stack.add_theme_constant_override("separation", 4)
	col.add_child(panel_stack)
	_main_buttons()
	var foot := _label("Left/Right click: fire rifts   ·   E: carry   ·   Space: jump   ·   R: restart   ·   Esc: pause", font_light, 15, Color(1, 1, 1, 0.45))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.position = Vector2(110, -60)
	menu_root.add_child(foot)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _clear_stack() -> void:
	for c in panel_stack.get_children():
		c.queue_free()

func _main_buttons() -> void:
	_clear_stack()
	var next_lvl := clampi(Game.unlocked - 1, 0, Game.LEVEL_COUNT - 1)
	if Game.unlocked > 1:
		_button(panel_stack, "CONTINUE  ·  CHAMBER %02d" % (next_lvl + 1), func() -> void: start_level.emit(next_lvl))
	_button(panel_stack, "NEW GAME", func() -> void: start_level.emit(0))
	_button(panel_stack, "CHAMBERS", _chamber_select)
	_button(panel_stack, "SETTINGS", func() -> void: _settings(panel_stack, _main_buttons))
	_button(panel_stack, "QUIT", func() -> void: get_tree().quit())

func _chamber_select() -> void:
	_clear_stack()
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	panel_stack.add_child(grid)
	for i in Game.LEVEL_COUNT:
		var ok := i < Game.unlocked
		var done := Game.completed.has(i)
		var label := "%02d  %s%s" % [i + 1, Levels.NAMES[i], "  ✓" if done else ""]
		var b := _button(grid, label if ok else "%02d  ———" % (i + 1), func() -> void: start_level.emit(i), ok)
		b.custom_minimum_size = Vector2(330, 44)
	_button(panel_stack, "BACK", _main_buttons)

func _settings(parent: Control, back: Callable) -> void:
	for c in parent.get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	parent.add_child(box)
	_slider(box, "MOUSE SENSITIVITY", "mouse_sens", 0.02, 0.4, 0.01)
	_slider(box, "FIELD OF VIEW", "fov", 70.0, 110.0, 1.0)
	_slider(box, "MASTER VOLUME", "volume", 0.0, 1.0, 0.05)
	_slider(box, "MUSIC VOLUME", "music", 0.0, 1.0, 0.05)
	_toggle(box, "FULLSCREEN", "fullscreen")
	_toggle(box, "RAY TRACED REFLECTIONS", "raytracing")
	_cycle(box, "GLOBAL ILLUMINATION", "gi", ["OFF", "HIGH", "ULTRA"])
	_cycle(box, "RIFT RECURSION", "portal_depth", ["", "1", "2", "3"], 1)
	_toggle(box, "INVERT Y", "invert_y")
	_button(box, "BACK", back)

func _slider(parent: Control, text: String, key: String, mn: float, mx: float, step: float) -> void:
	var row := HBoxContainer.new()
	var l := _label(_spaced(text), font_bold, 14, Color(0.8, 0.86, 0.92))
	l.custom_minimum_size = Vector2(300, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(Game.settings[key])
	s.custom_minimum_size = Vector2(240, 24)
	s.theme = theme
	var val := _label("%.2f" % s.value if step < 1.0 else "%d" % s.value, font_bold, 14, ACCENT)
	s.value_changed.connect(func(v: float) -> void:
		Game.set_setting(key, v)
		val.text = "%.2f" % v if step < 1.0 else "%d" % v)
	row.add_child(s)
	row.add_child(val)
	parent.add_child(row)

func _toggle(parent: Control, text: String, key: String) -> void:
	var b: Button
	b = _button(parent, "%s: %s" % [text, "ON" if Game.settings[key] else "OFF"], func() -> void:
		Game.set_setting(key, not Game.settings[key])
		b.text = _spaced("%s: %s" % [text, "ON" if Game.settings[key] else "OFF"]))

func _cycle(parent: Control, text: String, key: String, names: Array, mn := 0) -> void:
	var b: Button
	b = _button(parent, "%s: %s" % [text, names[int(Game.settings[key])]], func() -> void:
		var v := int(Game.settings[key]) + 1
		if v >= names.size():
			v = mn
		Game.set_setting(key, v)
		b.text = _spaced("%s: %s" % [text, names[v]]))

func show_pause() -> void:
	_clear_menu()
	pause_root = Control.new()
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.theme = theme
	menu_layer.add_child(pause_root)
	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.01, 0.02, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.add_child(bg)
	var col := VBoxContainer.new()
	col.position = Vector2(110, 180)
	col.add_theme_constant_override("separation", 6)
	pause_root.add_child(col)
	col.add_child(_label(_spaced("PAUSED"), font_light, 56, Color(1, 1, 1)))
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 30)
	col.add_child(sp)
	panel_stack = VBoxContainer.new()
	col.add_child(panel_stack)
	_pause_buttons()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _pause_buttons() -> void:
	_clear_stack()
	_button(panel_stack, "RESUME", func() -> void: resume_requested.emit())
	_button(panel_stack, "RESTART CHAMBER", func() -> void: restart_requested.emit())
	_button(panel_stack, "SETTINGS", func() -> void: _settings(panel_stack, _pause_buttons))
	_button(panel_stack, "MAIN MENU", func() -> void: menu_requested.emit())

func hide_menus() -> void:
	_clear_menu()

func show_ending() -> void:
	_clear_menu()
	menu_root = Control.new()
	menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.theme = theme
	menu_layer.add_child(menu_root)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	menu_root.add_child(col)
	var a := _label(_spaced("ALL CHAMBERS RESOLVED"), font_light, 54, Color(1, 1, 1))
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(a)
	var b := _label("The geometry has run out of ways to be impossible.\nThank you for playing RIFTWORKS.", font_light, 22, Color(0.8, 0.9, 1.0))
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(b)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 30)
	col.add_child(sp)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(hb)
	var mb := _button(hb, "MAIN MENU", func() -> void: menu_requested.emit())
	mb.alignment = HORIZONTAL_ALIGNMENT_CENTER
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
