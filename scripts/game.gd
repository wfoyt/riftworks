extends Node
## Global game state: settings, progression, input map, command-line options.

const SAVE_PATH := "user://riftworks_save.cfg"
const LEVEL_COUNT := 10

# Physics layers (bit values).
const L_WORLD := 1
const L_PLAYER := 2
const L_PROPS := 4
const L_CUT := 8
const L_TRIGGER := 16
const L_FIELD := 32

# Render layers.
const R_DEFAULT := 1
const R_VIEWMODEL := 2      # only main camera
const R_PLAYER_BODY := 4    # only portal cameras (see yourself through rifts)

const COLOR_A := Color(0.13, 0.85, 1.0)   # cyan rift
const COLOR_B := Color(1.0, 0.18, 0.62)   # magenta rift

signal settings_changed
signal exit_reached
signal player_died

var unlocked := 1
var completed := {}
var settings := {
	"mouse_sens": 0.11,
	"fov": 90.0,
	"fullscreen": true,
	"raytracing": true,
	"portal_depth": 3,
	"gi": 2,            # 0 off, 1 high (VoxelGI 128), 2 ultra (VoxelGI 256)
	"volume": 0.8,
	"music": 0.45,
	"invert_y": false,
	"msaa": 2,
}
var cmd := {}   # command-line user args (key -> value)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	_parse_args()
	load_save()
	apply_window()

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a).trim_prefix("--")
		var eq := s.find("=")
		if eq >= 0:
			cmd[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			cmd[s] = "1"

func has_cmd(k: String) -> bool:
	return cmd.has(k)

func is_automation() -> bool:
	return cmd.has("shot") or cmd.has("test") or cmd.has("tour")

func _add_key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)

func _add_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)

func _setup_input() -> void:
	_add_key("move_forward", [KEY_W, KEY_UP])
	_add_key("move_back", [KEY_S, KEY_DOWN])
	_add_key("move_left", [KEY_A, KEY_LEFT])
	_add_key("move_right", [KEY_D, KEY_RIGHT])
	_add_key("jump", [KEY_SPACE])
	_add_key("interact", [KEY_E, KEY_F])
	_add_key("pause", [KEY_ESCAPE])
	_add_key("restart", [KEY_R])
	_add_key("fire_primary", [KEY_Q])
	_add_mouse("fire_primary", MOUSE_BUTTON_LEFT)
	_add_mouse("fire_secondary", MOUSE_BUTTON_RIGHT)
	_add_key("screenshot", [KEY_F12])

func load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	unlocked = int(cf.get_value("progress", "unlocked", 1))
	completed = cf.get_value("progress", "completed", {})
	for k in settings.keys():
		settings[k] = cf.get_value("settings", k, settings[k])

func save() -> void:
	if is_automation():
		return
	var cf := ConfigFile.new()
	cf.set_value("progress", "unlocked", unlocked)
	cf.set_value("progress", "completed", completed)
	for k in settings.keys():
		cf.set_value("settings", k, settings[k])
	cf.save(SAVE_PATH)

func set_setting(k: String, v) -> void:
	settings[k] = v
	save()
	if k == "fullscreen":
		apply_window()
	settings_changed.emit()

func apply_window() -> void:
	if is_automation():
		return
	if settings["fullscreen"]:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func mark_completed(level: int) -> void:
	completed[level] = true
	unlocked = clampi(max(unlocked, level + 2), 1, LEVEL_COUNT)
	save()

func take_screenshot() -> String:
	var img := get_viewport().get_texture().get_image()
	var dir := OS.get_user_data_dir() + "/screenshots"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + "/riftworks_%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
	img.save_png(path)
	return path
