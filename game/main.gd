extends Node3D
## BattleBrian prototype: Brian vs Evil Brian on a 2D plane.
## Starts in demo mode (both CPU); press any P1 key to take over Brian.
## Command line (after --): shot=PATH [shot_time=SECONDS] saves a screenshot and quits.

var p1: Fighter
var p2: Fighter
var cam: Camera3D
var shake := 0.0
var round_n := 1
var round_over := 0.0
var demo := true
var versus := false
var bar1: ColorRect
var bar2: ColorRect
var back1: ColorRect
var back2: ColorRect
var banner: Label
var banner_t := 0.0
var hint: Label
var effects: Array = []
var args := {}

const BAR_W := 640.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	seed(int(args.get("seed", str(Time.get_ticks_usec()))))
	_inputs()
	for j in Input.get_connected_joypads():
		print("controller ", j, ": ", Input.get_joy_name(j))
	_world()
	p1 = _fighter("Brian", Color(0.42, 0.44, 0.47), -1.3, "p1")
	p2 = _fighter("Evil Brian", Color(0.50, 0.10, 0.13), 1.3, "p2")
	p1.opponent = p2
	p2.opponent = p1
	_ui()
	_show_banner("ROUND 1\nFIGHT!", 1.6)
	if args.has("shot"):
		var tm := get_tree().create_timer(float(args.get("shot_time", "4")))
		tm.timeout.connect(_take_shot)

func _take_shot() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args.shot)
	get_tree().quit()

# ---------------------------------------------------------------- setup
func _key(action: String, keys: Array, pad_buttons: Array = []) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in pad_buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b
		InputMap.action_add_event(action, j)

func _axis(action: String, axis: JoyAxis, value: float) -> void:
	var m := InputEventJoypadMotion.new()
	m.axis = axis
	m.axis_value = value
	InputMap.action_add_event(action, m)

# "kb_*" = keyboard, "pad_*" = any gamepad (Xbox layout). Fighters read a list
# of these prefixes, so the pad can drive Brian, or Evil Brian in 2-player mode.
func _inputs() -> void:
	_key("kb_left", [KEY_A, KEY_LEFT])
	_key("kb_right", [KEY_D, KEY_RIGHT])
	_key("kb_jump", [KEY_W, KEY_UP, KEY_SPACE])
	_key("kb_block", [KEY_S, KEY_DOWN])
	_key("kb_jab", [KEY_J])
	_key("kb_cross", [KEY_K])
	_key("kb_kick", [KEY_L])
	_key("kb_upper", [KEY_I])
	_key("kb_headbutt", [KEY_U])
	_key("pad_left", [], [JOY_BUTTON_DPAD_LEFT])
	_key("pad_right", [], [JOY_BUTTON_DPAD_RIGHT])
	_key("pad_jump", [], [JOY_BUTTON_A, JOY_BUTTON_DPAD_UP])
	_key("pad_block", [], [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_DOWN])
	_key("pad_jab", [], [JOY_BUTTON_X])
	_key("pad_cross", [], [JOY_BUTTON_Y])
	_key("pad_kick", [], [JOY_BUTTON_B])
	_key("pad_upper", [], [JOY_BUTTON_RIGHT_SHOULDER])
	_key("pad_headbutt", [], [JOY_BUTTON_BACK, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK])
	_axis("pad_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("pad_right", JOY_AXIS_LEFT_X, 1.0)
	_axis("pad_block", JOY_AXIS_LEFT_Y, 1.0)
	_axis("pad_block", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis("pad_upper", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	InputMap.action_set_deadzone("pad_block", 0.6)
	InputMap.action_set_deadzone("pad_upper", 0.6)

func _mat(c: Color, rough := 0.8, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

func _world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.12, 0.04, 0.16)
	sm.sky_horizon_color = Color(0.55, 0.12, 0.32)
	sm.ground_horizon_color = Color(0.3, 0.08, 0.2)
	sm.ground_bottom_color = Color(0.05, 0.02, 0.06)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 2.5, 3.5)
	fill.omni_range = 9.0
	fill.light_energy = 1.2
	fill.light_color = Color(1.0, 0.85, 0.9)
	add_child(fill)

	# stage
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 6)
	floor_.mesh = pm
	floor_.material_override = _mat(Color(0.16, 0.10, 0.20), 0.6)
	add_child(floor_)
	var edge := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(10, 0.02, 0.08)
	edge.mesh = bm
	edge.position = Vector3(0, 0.01, 1.0)
	edge.material_override = _mat(Color(0.95, 0.15, 0.45), 0.5, 2.5)
	add_child(edge)
	var edge2 := edge.duplicate()
	edge2.position.z = -1.0
	add_child(edge2)
	for x in [-4.6, 4.6]:
		var post := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 1.4
		post.mesh = cm
		post.position = Vector3(x, 0.7, 0)
		post.material_override = _mat(Color(1.0, 0.82, 0.25), 0.4, 1.5)
		add_child(post)
	var title := Label3D.new()
	title.text = "BATTLEBRIAN"
	title.font_size = 260
	title.outline_size = 40
	title.modulate = Color(1.0, 0.82, 0.25)
	title.outline_modulate = Color(0.6, 0.05, 0.25)
	title.position = Vector3(0, 3.9, -8.0)
	title.pixel_size = 0.009
	add_child(title)

	cam = Camera3D.new()
	cam.fov = 38.0
	add_child(cam)
	cam.position = Vector3(0, 1.35, 5.2)

func _fighter(n: String, shirt: Color, x: float, prefix: String) -> Fighter:
	var f := Fighter.new()
	f.display_name = n
	f.shirt_color = shirt
	f.prefix = prefix
	f.position = Vector3(x, 0, 0)
	f.facing = 1.0 if x < 0.0 else -1.0
	add_child(f)
	f.hit_landed.connect(_on_hit)
	return f

func _label(text: String, size: int, pos: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.08))
	l.add_theme_constant_override("outline_size", 8)
	return l

func _ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	var mk := func(x: float, col: Color) -> Array:
		var b := ColorRect.new()
		b.color = Color(0.1, 0.03, 0.08, 0.85)
		b.position = Vector2(x, 30)
		b.size = Vector2(BAR_W, 30)
		ui.add_child(b)
		var f := ColorRect.new()
		f.color = col
		f.position = Vector2(x + 4, 34)
		f.size = Vector2(BAR_W - 8, 22)
		ui.add_child(f)
		return [b, f]
	var a: Array = mk.call(60.0, Color(1.0, 0.82, 0.25))
	var b: Array = mk.call(1600.0 - 60.0 - BAR_W, Color(1.0, 0.82, 0.25))
	back1 = a[0]; bar1 = a[1]; back2 = b[0]; bar2 = b[1]
	ui.add_child(_label("BRIAN", 28, Vector2(64, 64)))
	var n2 := _label("EVIL BRIAN", 28, Vector2(1600 - 60 - BAR_W, 64), HORIZONTAL_ALIGNMENT_RIGHT)
	n2.size = Vector2(BAR_W, 40)
	ui.add_child(n2)
	banner = _label("", 96, Vector2(0, 300), HORIZONTAL_ALIGNMENT_CENTER)
	banner.size = Vector2(1600, 300)
	banner.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	banner.add_theme_constant_override("outline_size", 20)
	ui.add_child(banner)
	hint = _label("", 17, Vector2(0, 856), HORIZONTAL_ALIGNMENT_CENTER)
	hint.size = Vector2(1600, 40)
	ui.add_child(hint)
	_update_hint()

func _update_hint() -> void:
	var kb := "KEYS: A/D move  W jump  S block  J jab  K cross  L kick  I uppercut  U BONK"
	var pad := "PAD: stick move  A jump  LT/LB block  X jab  Y cross  B kick  RT/RB uppercut  View BONK  START 2-player"
	if demo:
		hint.text = "DEMO - press anything to play!     " + pad
	elif versus:
		hint.text = "Brian = " + kb + "     Evil Brian = controller   (START: back to CPU)"
	else:
		hint.text = pad + "     " + kb

func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	banner_t = secs

# ---------------------------------------------------------------- loop
func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventJoypadButton and ev.pressed and ev.button_index == JOY_BUTTON_START:
		versus = not versus
		demo = false
		p1.is_cpu = false
		p1.inputs = ["kb"] if versus else ["kb", "pad"]
		p2.is_cpu = not versus
		p2.inputs = ["pad"]
		_show_banner("2 PLAYERS!\nKEYBOARD vs CONTROLLER" if versus else "1 PLAYER\nvs CPU", 1.4)
		_update_hint()
		_rumble(0.4, 0.4, 0.25)
		return
	if demo and (ev is InputEventKey or ev is InputEventJoypadButton) and ev.is_pressed():
		demo = false
		p1.is_cpu = false
		_update_hint()

func _rumble(weak: float, strong: float, secs: float) -> void:
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, weak, strong, secs)

func _process(dt: float) -> void:
	dt = minf(dt, 1.0 / 30.0)
	p1.tick(dt)
	p2.tick(dt)

	bar1.size.x = (BAR_W - 8) * p1.hp / 100.0
	bar2.size.x = (BAR_W - 8) * p2.hp / 100.0
	bar2.position.x = back2.position.x + 4 + (BAR_W - 8) - bar2.size.x
	for pair in [[bar1, p1], [bar2, p2]]:
		var hp: float = pair[1].hp
		pair[0].color = Color(1.0, 0.82, 0.25) if hp > 30 else Color(1.0, 0.25, 0.3)

	if round_over <= 0.0 and (p1.state == "ko" or p2.state == "ko"):
		round_over = 3.6
		_show_banner("K.O.!\n%s WINS" % ("BRIAN" if p2.state == "ko" else "EVIL BRIAN"), 3.0)
	if round_over > 0.0:
		round_over -= dt
		if round_over <= 0.0:
			round_n += 1
			p1.reset(-1.3)
			p2.reset(1.3)
			_show_banner("ROUND %d\nFIGHT!" % round_n, 1.6)

	if banner_t > 0.0:
		banner_t -= dt
		if banner_t <= 0.0:
			banner.text = ""

	# camera: follow the midpoint, pull back as they separate
	var mid := (p1.position.x + p2.position.x) * 0.5
	var sep := absf(p1.position.x - p2.position.x)
	var target := Vector3(mid, 1.35, 4.4 + sep * 0.45)
	cam.position = cam.position.lerp(target, 1.0 - exp(-4.0 * dt))
	var sh := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.06
	shake = maxf(0.0, shake - dt * 5.0)
	cam.look_at(Vector3(cam.position.x, 1.05, 0) + sh, Vector3.UP)

	for fx in effects.duplicate():
		fx.t += dt
		var node: Node3D = fx.node
		if fx.kind == "spark":
			node.scale = Vector3.ONE * (0.4 + fx.t * 6.0)
			(node as MeshInstance3D).transparency = clampf(fx.t / 0.18, 0.0, 1.0)
			if fx.t > 0.18:
				node.queue_free()
				effects.erase(fx)
		else:
			node.position.y += dt * 0.8
			(node as Label3D).modulate.a = clampf(1.0 - fx.t / 0.8, 0.0, 1.0)
			if fx.t > 0.8:
				node.queue_free()
				effects.erase(fx)

func _on_hit(_a: Fighter, d: Fighter, dmg: float, pos: Vector3, blocked: bool) -> void:
	var s := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 0.12
	sp.height = 0.24
	s.mesh = sp
	s.material_override = _mat(Color(0.5, 0.8, 1.0) if blocked else Color(1.0, 0.85, 0.3), 0.3, 6.0)
	s.position = pos
	add_child(s)
	effects.append({"node": s, "t": 0.0, "kind": "spark"})
	var l := Label3D.new()
	l.text = "BLOCK" if blocked else str(int(dmg))
	if not blocked and _a.move_name == "headbutt":
		l.text = "BONK! " + str(int(dmg))
	l.font_size = 64
	l.outline_size = 16
	l.modulate = Color(0.6, 0.85, 1.0) if blocked else Color(1.0, 0.9, 0.4)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos + Vector3(0, 0.35, 0.1)
	l.pixel_size = 0.004
	add_child(l)
	effects.append({"node": l, "t": 0.0, "kind": "text"})
	shake = 0.6 if blocked else minf(1.5, 0.4 + dmg * 0.08)
	if d.state == "ko":
		shake = 2.0
	# rumble whenever a human-controlled fighter is involved
	if not demo and (not _a.is_cpu or not d.is_cpu):
		if d.state == "ko":
			_rumble(1.0, 1.0, 0.6)
		elif blocked:
			_rumble(0.3, 0.0, 0.08)
		else:
			_rumble(0.4 + dmg * 0.03, dmg * 0.05, 0.12 + dmg * 0.01)
