extends Node3D
## BattleBrian prototype: Brian vs Evil Brian on a 2D plane.
## Starts in demo mode (both CPU); press anything to take over Brian.
## Command line (after --): shot=PATH [shot_time=SECONDS] saves a screenshot and quits;
## test_super=1 / test_hat=1 trigger those moves early (for screenshots).

var p1: Fighter
var p2: Fighter
var cam: Camera3D
var sun: DirectionalLight3D
var env: Environment
var shake := 0.0
var round_n := 1
var round_over := 0.0
var demo := true
var versus := false
var bars := {}            # fighter -> {"hp": ColorRect, "hp_back":, "sp":, "sp_back":, "ready": Label}
var banner: Label
var banner_t := 0.0
var callout: Label
var callout_t := 0.0
var hint: Label
var effects: Array = []
var hats: Array = []
var args := {}

# super cinematic
var cine: Fighter = null
var cine_t := 0.0
var cine_light: OmniLight3D
var glint: Sprite3D
var glint_played := false

var sfx_thud: AudioStreamPlayer
var sfx_ting: AudioStreamPlayer
var sfx_whoosh: AudioStreamPlayer

const BAR_W := 640.0
const SP_W := 380.0
const SPIN_END := 1.25
const HOLD_END := 2.2

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	seed(int(args.get("seed", str(Time.get_ticks_usec()))))
	_inputs()
	_world()
	_sounds()
	p1 = _fighter("Brian", Color(0.42, 0.44, 0.47), -1.3, "p1")
	p2 = _fighter("Evil Brian", Color(0.50, 0.10, 0.13), 1.3, "p2")
	p1.opponent = p2
	p2.opponent = p1
	_ui()
	_show_banner("ROUND 1\nFIGHT!", 1.6)
	if args.has("test_super"):
		get_tree().create_timer(0.4).timeout.connect(func():
			p1.meter = 0.0
			p1.vel = Vector3.ZERO
			p1._set_state("cine")
			_on_super(p1))
	if args.has("test_hat"):
		p2.position.x = 2.4
		get_tree().create_timer(0.4).timeout.connect(func(): p1._start_attack("hat"))
	if args.has("shot"):
		get_tree().create_timer(float(args.get("shot_time", "4"))).timeout.connect(_take_shot)

func _take_shot() -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args.shot)
	get_tree().quit()

# ---------------------------------------------------------------- input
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
	_key("kb_hat", [KEY_O])
	_key("kb_super", [KEY_P])
	_key("pad_left", [], [JOY_BUTTON_DPAD_LEFT])
	_key("pad_right", [], [JOY_BUTTON_DPAD_RIGHT])
	_key("pad_jump", [], [JOY_BUTTON_DPAD_UP])
	_key("pad_block", [], [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_DPAD_DOWN])
	_key("pad_jab", [], [JOY_BUTTON_X])
	_key("pad_cross", [], [JOY_BUTTON_Y])
	_key("pad_kick", [], [JOY_BUTTON_B])
	_key("pad_hat", [], [JOY_BUTTON_A])
	_key("pad_upper", [], [JOY_BUTTON_RIGHT_SHOULDER])
	_key("pad_super", [])
	_key("pad_headbutt", [], [JOY_BUTTON_BACK, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK])
	_axis("pad_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("pad_right", JOY_AXIS_LEFT_X, 1.0)
	_axis("pad_jump", JOY_AXIS_LEFT_Y, -1.0)
	_axis("pad_block", JOY_AXIS_LEFT_Y, 1.0)
	_axis("pad_block", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis("pad_super", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	for a in ["pad_jump", "pad_block", "pad_super"]:
		InputMap.action_set_deadzone(a, 0.6)

# ---------------------------------------------------------------- world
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
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.12, 0.04, 0.16)
	sm.sky_horizon_color = Color(0.55, 0.12, 0.32)
	sm.ground_horizon_color = Color(0.3, 0.08, 0.2)
	sm.ground_bottom_color = Color(0.05, 0.02, 0.06)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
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
	cine_light = OmniLight3D.new()
	cine_light.omni_range = 2.5
	cine_light.light_energy = 0.0
	cine_light.light_color = Color(1.0, 0.92, 0.85)
	add_child(cine_light)

	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 6)
	floor_.mesh = pm
	floor_.material_override = _mat(Color(0.16, 0.10, 0.20), 0.6)
	add_child(floor_)
	for z in [1.0, -1.0]:
		var edge := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(10, 0.02, 0.08)
		edge.mesh = bm
		edge.position = Vector3(0, 0.01, z)
		edge.material_override = _mat(Color(0.95, 0.15, 0.45), 0.5, 2.5)
		add_child(edge)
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
	cam.near = 0.02
	add_child(cam)
	cam.position = Vector3(0, 1.35, 5.2)

	glint = Sprite3D.new()
	glint.texture = _star_texture()
	glint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	glint.shaded = false
	glint.no_depth_test = true
	glint.pixel_size = 0.0007
	glint.visible = false
	add_child(glint)

func _star_texture() -> ImageTexture:
	var s := 128
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var c := s / 2.0
	for y in s:
		for x in s:
			var dx := (x - c) / c
			var dy := (y - c) / c
			var r := sqrt(dx * dx + dy * dy)
			var core := clampf(1.0 - r * 3.5, 0.0, 1.0)
			var ray := maxf(clampf(1.0 - absf(dx) * 22.0, 0.0, 1.0) * clampf(1.0 - absf(dy), 0.0, 1.0),
				clampf(1.0 - absf(dy) * 22.0, 0.0, 1.0) * clampf(1.0 - absf(dx), 0.0, 1.0))
			var d1 := absf(dx - dy) / 1.414
			var d2 := absf(dx + dy) / 1.414
			var diag := maxf(clampf(1.0 - d1 * 26.0, 0.0, 1.0), clampf(1.0 - d2 * 26.0, 0.0, 1.0)) * clampf(1.0 - r * 1.8, 0.0, 1.0) * 0.7
			var a := clampf(core + ray + diag, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 0.92, a))
	return ImageTexture.create_from_image(img)

# ---------------------------------------------------------------- sounds (made in code)
func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 44100
	w.data = data
	return w

func _player(stream: AudioStream, db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p

func _sounds() -> void:
	var rate := 44100.0
	var thud := PackedFloat32Array()
	var lp := 0.0
	for i in int(rate * 0.18):
		var tt := i / rate
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.18)
		thud.append((lp * 2.2 + sin(TAU * 90.0 * tt) * 0.8) * exp(-tt * 28.0))
	sfx_thud = _player(_wav(thud), -4.0)
	var ting := PackedFloat32Array()
	for i in int(rate * 0.9):
		var tt := i / rate
		ting.append((sin(TAU * 2637.0 * tt) * 0.55 + sin(TAU * 3951.0 * tt) * 0.35 + sin(TAU * 5274.0 * tt) * 0.15) * exp(-tt * 5.0) * 0.6)
	sfx_ting = _player(_wav(ting), -6.0)
	var wh := PackedFloat32Array()
	lp = 0.0
	for i in int(rate * 1.2):
		var tt := i / rate
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.05 + 0.25 * sin(PI * tt / 1.2))
		wh.append(lp * sin(PI * tt / 1.2) * 1.4)
	sfx_whoosh = _player(_wav(wh), -8.0)

# ---------------------------------------------------------------- fighters / UI
func _fighter(n: String, shirt: Color, x: float, prefix: String) -> Fighter:
	var f := Fighter.new()
	f.display_name = n
	f.shirt_color = shirt
	f.prefix = prefix
	f.glasses = n == "Brian"
	f.position = Vector3(x, 0, 0)
	f.facing = 1.0 if x < 0.0 else -1.0
	add_child(f)
	f.hit_landed.connect(_on_hit)
	f.hat_thrown.connect(_on_hat)
	f.super_started.connect(_on_super)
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

func _rect(ui: CanvasLayer, pos: Vector2, size: Vector2, col: Color) -> ColorRect:
	var r := ColorRect.new()
	r.position = pos
	r.size = size
	r.color = col
	ui.add_child(r)
	return r

func _ui() -> void:
	var W := get_viewport().get_visible_rect().size.x
	var ui := CanvasLayer.new()
	add_child(ui)
	for f: Fighter in [p1, p2]:
		var left: bool = f == p1
		var x := 60.0 if left else W - 60.0 - BAR_W
		var b := {}
		b.hp_back = _rect(ui, Vector2(x, 30), Vector2(BAR_W, 30), Color(0.1, 0.03, 0.08, 0.85))
		b.hp = _rect(ui, Vector2(x + 4, 34), Vector2(BAR_W - 8, 22), Color(1.0, 0.82, 0.25))
		var sx := x if left else x + BAR_W - SP_W
		b.sp_back = _rect(ui, Vector2(sx, 104), Vector2(SP_W, 16), Color(0.1, 0.03, 0.08, 0.85))
		b.sp = _rect(ui, Vector2(sx + 3, 107), Vector2(0, 10), Color(0.3, 0.85, 1.0))
		var name_l := _label(f.display_name.to_upper(), 28, Vector2(x + 4, 62), HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT)
		name_l.size = Vector2(BAR_W - 8, 40)
		ui.add_child(name_l)
		var rd := _label("SUPER READY!", 20, Vector2(sx, 122), HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT)
		rd.size = Vector2(SP_W, 30)
		rd.add_theme_color_override("font_color", Color(0.5, 0.95, 1.0))
		rd.visible = false
		ui.add_child(rd)
		b.ready = rd
		bars[f] = b
	banner = _label("", 96, Vector2(0, 300), HORIZONTAL_ALIGNMENT_CENTER)
	banner.size = Vector2(W, 300)
	banner.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	banner.add_theme_constant_override("outline_size", 20)
	ui.add_child(banner)
	callout = _label("", 72, Vector2(0, 690), HORIZONTAL_ALIGNMENT_CENTER)
	callout.size = Vector2(W, 120)
	callout.add_theme_color_override("font_color", Color(0.5, 0.95, 1.0))
	callout.add_theme_constant_override("outline_size", 18)
	ui.add_child(callout)
	hint = _label("", 17, Vector2(0, 856), HORIZONTAL_ALIGNMENT_CENTER)
	hint.size = Vector2(W, 40)
	ui.add_child(hint)
	if DisplayServer.is_touchscreen_available() or args.has("touch"):
		_touch_ui(ui, W)
	_update_hint()

func _update_hint() -> void:
	var kb := "KEYS: A/D move  W jump  S block  J jab  K cross  L kick  I uppercut  U bonk  O hat  P SUPER"
	var pad := "PAD: stick move  UP jump  LT block  X jab  Y cross  B kick  A hat  RB uppercut  View bonk  RT SUPER  START 2P"
	if demo:
		hint.text = "DEMO - press anything to play!     " + pad
	elif versus:
		hint.text = "Brian = " + kb + "     Evil Brian = controller (START: CPU)"
	else:
		hint.text = pad + "     " + kb

func _show_banner(text: String, secs: float) -> void:
	banner.text = text
	banner_t = secs

func _show_callout(text: String, secs: float) -> void:
	callout.text = text
	callout_t = secs

func _rumble(weak: float, strong: float, secs: float) -> void:
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, weak, strong, secs)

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

func _process(dt: float) -> void:
	dt = minf(dt, 1.0 / 30.0)
	if cine:
		_cine(dt)
	else:
		p1.tick(dt)
		p2.tick(dt)
		_update_hats(dt)
		_rounds(dt)
		_follow_cam(dt)
	_update_ui()
	_update_effects(dt)

func _update_ui() -> void:
	var tt := Time.get_ticks_msec() / 1000.0
	for f: Fighter in [p1, p2]:
		var b: Dictionary = bars[f]
		var hp_bar: ColorRect = b.hp
		var w: float = (BAR_W - 8) * f.hp / 100.0
		hp_bar.size.x = w
		if f == p2:
			hp_bar.position.x = (b.hp_back as ColorRect).position.x + 4 + (BAR_W - 8) - w
		hp_bar.color = Color(1.0, 0.82, 0.25) if f.hp > 30 else Color(1.0, 0.25, 0.3)
		var sp: ColorRect = b.sp
		var sw: float = (SP_W - 6) * f.meter / 100.0
		sp.size.x = sw
		if f == p2:
			sp.position.x = (b.sp_back as ColorRect).position.x + 3 + (SP_W - 6) - sw
		var full: bool = f.meter >= 100.0
		var pulse := 0.5 + 0.5 * sin(tt * 10.0)
		sp.color = Color(0.3 + 0.7 * pulse, 0.85, 1.0) if full else Color(0.3, 0.75, 1.0)
		(b.ready as Label).visible = full and pulse > 0.25
	if banner_t > 0.0:
		banner_t -= get_process_delta_time()
		if banner_t <= 0.0:
			banner.text = ""
	if callout_t > 0.0:
		callout_t -= get_process_delta_time()
		if callout_t <= 0.0:
			callout.text = ""

func _rounds(dt: float) -> void:
	if round_over <= 0.0 and (p1.state == "ko" or p2.state == "ko"):
		round_over = 3.6
		_show_banner("K.O.!\n%s WINS" % ("BRIAN" if p2.state == "ko" else "EVIL BRIAN"), 3.0)
	if round_over > 0.0:
		round_over -= dt
		if round_over <= 0.0:
			round_n += 1
			p1.reset(-1.3)
			p2.reset(1.3)
			for h in hats:
				(h.node as Node3D).queue_free()
			hats.clear()
			p1.hat_out = false
			p2.hat_out = false
			_show_banner("ROUND %d\nFIGHT!" % round_n, 1.6)

func _follow_cam(dt: float) -> void:
	var mid := (p1.position.x + p2.position.x) * 0.5
	var sep := absf(p1.position.x - p2.position.x)
	var target := Vector3(mid, 1.35, 4.4 + sep * 0.45)
	cam.position = cam.position.lerp(target, 1.0 - exp(-4.0 * dt))
	var sh := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.06
	shake = maxf(0.0, shake - dt * 5.0)
	cam.look_at(Vector3(cam.position.x, 1.05, 0) + sh, Vector3.UP)

# ---------------------------------------------------------------- super cinematic
func _on_super(f: Fighter) -> void:
	cine = f
	cine_t = 0.0
	glint_played = false
	banner_t = 0.0
	banner.text = ""
	_show_callout("", 0.0)
	sfx_whoosh.play()
	_rumble(0.3, 0.0, 1.2)

func _cine(dt: float) -> void:
	cine_t += dt
	var f := cine
	f.pose_only(dt)
	var H := f.head_world()
	# orbit: start from the side (camera at +Z), spin a full turn plus a quarter,
	# ending in front of the face (+X when facing right, -X when facing left)
	var a1 := TAU + f.facing * PI * 0.5
	var a: float
	var R: float
	var h: float
	if cine_t < SPIN_END:
		var u := cine_t / SPIN_END
		u = u * u * (3.0 - 2.0 * u)
		a = lerpf(0.0, a1, u)
		R = lerpf(2.8, 0.58, u)
		h = lerpf(0.35, 0.03, u)
	else:
		a = a1
		R = lerpf(0.58, 0.50, clampf((cine_t - SPIN_END) / (HOLD_END - SPIN_END), 0.0, 1.0))
		h = 0.03
	cam.position = H + Vector3(sin(a) * R, h, cos(a) * R)
	cam.look_at(H + Vector3(0, -0.01, 0), Vector3.UP)
	sun.light_energy = lerpf(sun.light_energy, 0.25, 1.0 - exp(-6.0 * dt))
	env.ambient_light_energy = lerpf(env.ambient_light_energy, 0.35, 1.0 - exp(-6.0 * dt))
	cine_light.global_position = cam.position + Vector3(0, 0.45, 0)
	cine_light.light_energy = lerpf(cine_light.light_energy, 0.9, 1.0 - exp(-8.0 * dt))

	var g := (cine_t - (SPIN_END + 0.12)) / 0.7
	if g > 0.0 and g < 1.0:
		if not glint_played:
			glint_played = true
			sfx_ting.play()
			_show_callout("BEARD BARRAGE!!", 1.6)
		glint.visible = true
		var eye := f.eye_world()
		glint.global_position = eye + (cam.position - eye).normalized() * 0.02
		var s := sin(g * PI)
		glint.scale = Vector3.ONE * (0.2 + s * 1.3)
		glint.modulate = Color(1, 1, 1, s)
	else:
		glint.visible = false

	if cine_t >= HOLD_END:
		glint.visible = false
		cine = null
		sun.light_energy = 1.4
		env.ambient_light_energy = 0.9
		cine_light.light_energy = 0.0
		f.begin_super()
		shake = 1.0

# ---------------------------------------------------------------- hats
func _make_hat() -> Node3D:
	var root := Node3D.new()
	var tan := _mat(Color(0.80, 0.55, 0.28), 0.8)
	var dark := _mat(Color(0.12, 0.10, 0.09), 0.9)
	var crown := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.11
	sm.height = 0.11
	sm.is_hemisphere = true
	crown.mesh = sm
	crown.material_override = tan
	root.add_child(crown)
	var back := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.112
	bm.height = 0.112
	bm.is_hemisphere = true
	back.mesh = bm
	back.material_override = dark
	back.scale = Vector3(0.7, 0.97, 1.0)
	back.position = Vector3(-0.035, 0, 0)
	root.add_child(back)
	var brim := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.085
	cm.bottom_radius = 0.085
	cm.height = 0.012
	brim.mesh = cm
	brim.material_override = tan
	brim.position = Vector3(0.1, 0.005, 0)
	brim.scale = Vector3(1.1, 1.0, 1.2)
	root.add_child(brim)
	var patch := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.032
	pc.bottom_radius = 0.032
	pc.height = 0.006
	patch.mesh = pc
	patch.material_override = _mat(Color(0.35, 0.2, 0.1), 0.7)
	patch.position = Vector3(0.085, 0.055, 0)
	patch.rotation_degrees = Vector3(0, 0, -60)
	root.add_child(patch)
	add_child(root)
	return root

func _on_hat(f: Fighter, from: Vector3) -> void:
	var n := _make_hat()
	n.global_position = Vector3(from.x, f.position.y + 1.6, 0.0)
	hats.append({"node": n, "owner": f, "t": 0.0, "dir": f.facing, "hit": false, "back": false})
	_rumble(0.2, 0.0, 0.06)

func _update_hats(dt: float) -> void:
	for h in hats.duplicate():
		var n: Node3D = h.node
		var owner: Fighter = h.owner
		h.t += dt
		n.rotate_y(dt * 24.0)
		n.rotation.x = 0.25
		var travel := float(h.dir)
		if not h.back:
			n.position.x += travel * 6.5 * dt
			if h.t > 0.5 or absf(n.position.x) > 4.8:
				h.back = true
		else:
			var target := (owner.fist["r"] as Node3D).global_position
			target.z = 0.0
			var to := target - n.position
			travel = signf(to.x)
			if to.length() < 0.3 or h.t > 3.0:
				n.queue_free()
				hats.erase(h)
				owner.hat_out = false
				continue
			n.position += to.normalized() * 7.5 * dt
		var o := owner.opponent
		var oy := n.position.y - o.position.y
		if not h.hit and o.state != "ko" and absf(n.position.x - o.position.x) < 0.35 and oy > 0.7 and oy < 2.0:
			h.hit = true
			var blocked := o.state == "block" and o.facing == -travel
			if blocked:
				o.hp -= 1.0
				o.flash = 0.4
				o.gain(3.0)
			else:
				o.take_hit(7.0, 2.2 * travel, 0.0)
				owner.gain(7.0)
				o.gain(4.0)
			o.hitstop = 0.05
			_fx(n.position + Vector3(0, 0, 0.3), "BLOCK" if blocked else "HAT! 7", blocked, 7.0, o.state == "ko", owner, o)

# ---------------------------------------------------------------- hits / effects
func _on_hit(a: Fighter, d: Fighter, dmg: float, pos: Vector3, blocked: bool) -> void:
	var text := "BLOCK" if blocked else str(int(dmg))
	if not blocked and a.move_name == "headbutt":
		text = "BONK! " + str(int(dmg))
	elif not blocked and a.move_name == "super" and a.phase == int(a.move.final):
		text = "MEGA BONK! " + str(int(dmg))
	_fx(pos, text, blocked, dmg, d.state == "ko", a, d)

func _fx(pos: Vector3, text: String, blocked: bool, dmg: float, ko: bool, a: Fighter, d: Fighter) -> void:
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
	l.text = text
	l.font_size = 64
	l.outline_size = 16
	l.modulate = Color(0.6, 0.85, 1.0) if blocked else Color(1.0, 0.9, 0.4)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos + Vector3(0, 0.35, 0.1)
	l.pixel_size = 0.004
	add_child(l)
	effects.append({"node": l, "t": 0.0, "kind": "text"})
	shake = 0.6 if blocked else minf(1.5, 0.4 + dmg * 0.08)
	sfx_thud.pitch_scale = 1.4 if blocked else clampf(1.25 - dmg * 0.03, 0.6, 1.3)
	sfx_thud.play()
	if ko:
		shake = 2.0
	if not demo and (not a.is_cpu or not d.is_cpu):
		if ko:
			_rumble(1.0, 1.0, 0.6)
		elif blocked:
			_rumble(0.3, 0.0, 0.08)
		else:
			_rumble(0.4 + dmg * 0.03, dmg * 0.05, 0.12 + dmg * 0.01)

func _update_effects(dt: float) -> void:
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

# ---------------------------------------------------------------- touch controls (phones)
func _circle_tex(r: int, col: Color) -> ImageTexture:
	var img := Image.create(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	for y in r * 2:
		for x in r * 2:
			var d := Vector2(x - r + 0.5, y - r + 0.5).length()
			var a := clampf(r - d, 0.0, 1.0)
			var rim := clampf(1.0 - absf(d - (r - 4)) / 3.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a * (col.a + rim * 0.5)))
	return ImageTexture.create_from_image(img)

func _touch_button(ui: CanvasLayer, action: String, text: String, center: Vector2, r: int, col: Color) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var b := TouchScreenButton.new()
	b.texture_normal = _circle_tex(r, Color(col.r, col.g, col.b, 0.28))
	b.texture_pressed = _circle_tex(r, Color(col.r, col.g, col.b, 0.65))
	b.action = action
	b.passby_press = true
	b.position = center - Vector2(r, r)
	var l := _label(text, 26 if text.length() < 4 else 20, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	l.size = Vector2(r * 2, r * 2)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(l)
	ui.add_child(b)

func _touch_ui(ui: CanvasLayer, W: float) -> void:
	var dp := Color(0.9, 0.9, 1.0)
	_touch_button(ui, "touch_left", "◀", Vector2(110, 720), 72, dp)
	_touch_button(ui, "touch_right", "▶", Vector2(330, 720), 72, dp)
	_touch_button(ui, "touch_jump", "▲", Vector2(220, 600), 64, dp)
	_touch_button(ui, "touch_block", "BLOCK", Vector2(220, 830), 60, Color(0.5, 0.8, 1.0))
	var c := Vector2(W - 330, 690)
	_touch_button(ui, "touch_jab", "JAB", c + Vector2(-150, 40), 66, Color(0.4, 0.6, 1.0))
	_touch_button(ui, "touch_cross", "CROSS", c + Vector2(0, -60), 66, Color(1.0, 0.85, 0.3))
	_touch_button(ui, "touch_kick", "KICK", c + Vector2(150, 40), 66, Color(1.0, 0.35, 0.35))
	_touch_button(ui, "touch_upper", "UPPER", c + Vector2(0, 140), 66, Color(0.4, 1.0, 0.5))
	_touch_button(ui, "touch_hat", "HAT", c + Vector2(-150, -170), 58, Color(0.85, 0.6, 0.3))
	_touch_button(ui, "touch_headbutt", "BONK", c + Vector2(150, -170), 58, Color(1.0, 0.5, 0.9))
	_touch_button(ui, "touch_super", "SUPER", c + Vector2(260, -330), 62, Color(0.3, 0.95, 1.0))
	p1.inputs = ["kb", "pad", "touch"]
	hint.visible = false

func _input(ev: InputEvent) -> void:
	if demo and ev is InputEventScreenTouch and ev.pressed:
		demo = false
		p1.is_cpu = false
		_update_hint()
