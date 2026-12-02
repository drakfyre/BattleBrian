extends Node3D
class_name Fighter
## A procedural BattleBrian fighter: scanned head on a simple jointed body,
## pose-blended animation, moves, hat throw, super meter, and a CPU brain.

signal hit_landed(attacker: Fighter, defender: Fighter, dmg: float, pos: Vector3, blocked: bool)
signal hat_thrown(thrower: Fighter, from: Vector3)
signal super_started(f: Fighter)

@export var display_name := "Brian"
@export var shirt_color := Color(0.42, 0.44, 0.47)
@export var pants_color := Color(0.55, 0.45, 0.30)
@export var skin_color := Color(0.86, 0.64, 0.52)
@export var boot_color := Color(0.20, 0.15, 0.11)

var opponent: Fighter
var prefix := "p1"
var inputs: Array = ["kb", "pad"]   # input action prefixes this fighter reads
var is_cpu := true
var glasses := false
const GL_EYE_X := 0.038
const GL_Y := 0.175
const GL_Z := 0.108
const GL_ARM := 0.135
var hp := 100.0
var meter := 0.0                    # super meter, 0..100
var hat_out := false
var facing := 1.0                   # +1 = facing +X
var vel := Vector3.ZERO
var on_ground := true

var state := "idle"                 # idle, block, attack, hit, ko, cine
var state_t := 0.0
var stun := 0.0
var move: Dictionary = {}
var move_name := ""
var phase := 0
var phase_t := 0.0
var hit_phase := -1
var spawned := false
var hitstop := 0.0
var flash := 0.0
var t := 0.0

# CPU brain
var ai_t := 0.0
var ai_move := 0.0
var ai_block := false
var ai_attack := ""
var ai_jump := false

# rig
var body: Node3D
var hips: Node3D
var torso: Node3D
var head_pivot: Node3D
var head_model: Node3D
var sh := {}
var el := {}
var hipj := {}
var kn := {}
var fist := {}
var foot := {}
var mats: Array[StandardMaterial3D] = []

var pose := {}
var blend := 14.0

const GUARD := {"torso": 8.0, "head": -4.0, "sh_r": 35.0, "el_r": 115.0, "sh_l": 58.0, "el_l": 105.0,
	"hip_r": -14.0, "kn_r": -14.0, "hip_l": 16.0, "kn_l": -10.0, "crouch": 0.05, "fall": 0.0}
const BLOCK := {"torso": -6.0, "head": 12.0, "sh_r": 78.0, "el_r": 145.0, "sh_l": 84.0, "el_l": 140.0, "crouch": 0.09}
const HIT := {"torso": -26.0, "head": -28.0, "sh_r": 15.0, "el_r": 35.0, "sh_l": 5.0, "el_l": 30.0}
const KO := {"torso": -10.0, "head": -30.0, "sh_r": 160.0, "el_r": 10.0, "sh_l": 150.0, "el_l": 15.0,
	"hip_r": 10.0, "kn_r": -5.0, "hip_l": 25.0, "kn_l": -20.0, "fall": 90.0, "crouch": 0.0}
const AIR := {"hip_r": 45.0, "kn_r": -80.0, "hip_l": 70.0, "kn_l": -100.0}
const VICTORY := {"torso": -8.0, "head": -12.0, "sh_r": 175.0, "el_r": 20.0, "sh_l": 40.0, "el_l": 120.0}
const FLEX := {"torso": -8.0, "head": 0.0, "sh_r": 95.0, "el_r": 150.0, "sh_l": 95.0, "el_l": 150.0,
	"hip_r": -18.0, "kn_r": -20.0, "hip_l": 18.0, "kn_l": -20.0, "crouch": 0.12}

# phases: [duration, pose]; "hits" = phases that can hit (one hit each);
# "spawn" = phase that throws the hat; "step" = forward speed while attacking
const MOVES := {
	"jab": {"phases": [[0.06, {"sh_l": 70.0, "el_l": 60.0, "torso": 12.0}],
			[0.09, {"sh_l": 93.0, "el_l": 0.0, "torso": 17.0}], [0.15, {}]],
		"hits": [1], "reach": 0.95, "dmg": 4.0, "knock": 1.4, "limb": "fist_l"},
	"cross": {"phases": [[0.10, {"sh_r": 15.0, "el_r": 125.0, "torso": -6.0}],
			[0.10, {"sh_r": 96.0, "el_r": 0.0, "torso": 30.0, "hip_r": -28.0}], [0.22, {}]],
		"hits": [1], "reach": 1.02, "dmg": 9.0, "knock": 2.6, "limb": "fist_r"},
	"upper": {"phases": [[0.15, {"crouch": 0.22, "sh_r": -15.0, "el_r": 100.0, "torso": 18.0, "kn_r": -45.0, "kn_l": -45.0, "hip_r": 10.0, "hip_l": 30.0}],
			[0.12, {"crouch": -0.06, "sh_r": 168.0, "el_r": 40.0, "torso": -14.0, "head": -18.0}], [0.32, {}]],
		"hits": [1], "reach": 0.85, "dmg": 14.0, "knock": 1.5, "launch": 4.2, "limb": "fist_r"},
	"kick": {"phases": [[0.14, {"hip_r": 75.0, "kn_r": -115.0, "torso": -10.0, "sh_r": 25.0, "el_r": 90.0}],
			[0.12, {"hip_r": 98.0, "kn_r": -4.0, "torso": -24.0, "hip_l": -8.0}], [0.26, {}]],
		"hits": [1], "reach": 1.28, "dmg": 11.0, "knock": 3.4, "limb": "foot_r"},
	"headbutt": {"phases": [[0.20, {"torso": -28.0, "head": -22.0, "sh_r": 10.0, "el_r": 60.0, "sh_l": 10.0, "el_l": 60.0}],
			[0.10, {"torso": 48.0, "head": 30.0, "sh_r": -30.0, "el_r": 20.0, "sh_l": -30.0, "el_l": 20.0, "crouch": 0.12}], [0.34, {}]],
		"hits": [1], "reach": 0.8, "dmg": 16.0, "knock": 3.8, "limb": "head"},
	"hat": {"phases": [[0.16, {"sh_r": 178.0, "el_r": 135.0, "torso": -6.0, "head": 8.0}],
			[0.10, {"sh_r": 88.0, "el_r": 0.0, "torso": 26.0, "hip_r": -20.0}], [0.24, {}]],
		"hits": [], "spawn": 1, "reach": 0.0, "dmg": 0.0, "knock": 0.0, "limb": "fist_r"},
	"super": {"phases": [
			[0.10, {"crouch": 0.15, "torso": 20.0}],
			[0.06, {"sh_r": 96.0, "el_r": 0.0, "torso": 22.0}], [0.05, {"sh_r": 40.0, "el_r": 110.0}],
			[0.06, {"sh_l": 96.0, "el_l": 0.0, "torso": 16.0}], [0.05, {"sh_l": 50.0, "el_l": 110.0}],
			[0.06, {"sh_r": 96.0, "el_r": 0.0, "torso": 22.0}], [0.05, {"sh_r": 40.0, "el_r": 110.0}],
			[0.06, {"sh_l": 96.0, "el_l": 0.0, "torso": 16.0}], [0.05, {"sh_l": 50.0, "el_l": 110.0}],
			[0.06, {"sh_r": 100.0, "el_r": 0.0, "torso": 24.0}], [0.05, {"sh_r": 40.0, "el_r": 110.0}],
			[0.06, {"sh_l": 100.0, "el_l": 0.0, "torso": 18.0}],
			[0.22, {"torso": -32.0, "head": -26.0, "sh_r": 0.0, "el_r": 60.0, "sh_l": 0.0, "el_l": 60.0}],
			[0.12, {"torso": 52.0, "head": 34.0, "sh_r": -35.0, "el_r": 20.0, "sh_l": -35.0, "el_l": 20.0, "crouch": 0.14}],
			[0.45, {}]],
		"hits": [1, 3, 5, 7, 9, 11, 13], "reach": 1.05, "dmg": 3.5, "knock": 0.5, "step": 1.6,
		"final": 13, "final_dmg": 18.0, "final_knock": 4.5, "final_launch": 5.5, "limb": "fist_r"},
}

func _ready() -> void:
	_build()
	for k in GUARD:
		pose[k] = GUARD[k]

# ---------------------------------------------------------------- building
func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	mats.append(m)
	return m

func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n

func _part(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c

func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b

func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	return s

func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	return c

func _build() -> void:
	var shirt := _mat(shirt_color)
	var pants := _mat(pants_color)
	var skin := _mat(skin_color)
	var boots := _mat(boot_color)
	body = _pivot(self, Vector3.ZERO)          # pivot at the feet (K.O. fall)
	hips = _pivot(body, Vector3(0, 0.9, 0))
	_part(hips, _box(Vector3(0.30, 0.20, 0.44)), pants, Vector3(0, 0.0, 0))
	torso = _pivot(hips, Vector3(0, 0.06, 0))
	_part(torso, _box(Vector3(0.30, 0.52, 0.50)), shirt, Vector3(0, 0.27, 0))
	_part(torso, _sphere(0.22), shirt, Vector3(0.06, 0.2, 0), Vector3(1.0, 1.1, 1.15))   # belly
	_part(torso, _sphere(0.12), shirt, Vector3(0, 0.5, 0.2), Vector3(1.2, 0.8, 1.0))     # shoulders
	_part(torso, _sphere(0.12), shirt, Vector3(0, 0.5, -0.2), Vector3(1.2, 0.8, 1.0))
	_part(torso, _cyl(0.075, 0.12), skin, Vector3(0, 0.58, 0))                           # neck
	head_pivot = _pivot(torso, Vector3(0.0, 0.53, 0))
	var head_res := load("res://assets/brian_head.glb")
	if head_res:
		head_model = head_res.instantiate()
		head_model.rotation_degrees.y = 90.0      # scan faces +Z; fighters face +X
		head_pivot.add_child(head_model)
		if glasses:
			_add_glasses()
	else:
		head_model = _part(head_pivot, _sphere(0.12), skin, Vector3(0, 0.16, 0))
	for side in ["r", "l"]:
		var z := 0.31 if side == "r" else -0.31
		var s := _pivot(torso, Vector3(0, 0.47, z))
		_part(s, _cyl(0.085, 0.17), shirt, Vector3(0, -0.06, 0))
		_part(s, _capsule(0.068, 0.34), skin, Vector3(0, -0.15, 0))
		var e := _pivot(s, Vector3(0, -0.30, 0))
		_part(e, _capsule(0.06, 0.30), skin, Vector3(0, -0.13, 0))
		var f := _part(e, _sphere(0.07), skin, Vector3(0, -0.29, 0))
		sh[side] = s
		el[side] = e
		fist[side] = f
		var hz := 0.12 if side == "r" else -0.12
		var hp_ := _pivot(hips, Vector3(0, -0.04, hz))
		_part(hp_, _capsule(0.105, 0.46), pants, Vector3(0, -0.2, 0))
		var k := _pivot(hp_, Vector3(0, -0.42, 0))
		_part(k, _capsule(0.09, 0.44), pants, Vector3(0, -0.2, 0))
		var b := _part(k, _box(Vector3(0.30, 0.12, 0.15)), boots, Vector3(0.06, -0.42, 0))
		hipj[side] = hp_
		kn[side] = k
		foot[side] = b

## A point on one eye of the scanned head, in world space (for the super glint).
func eye_world() -> Vector3:
	# head-model space (scan): +Z = face, +Y = up, X = sideways; origin = neck cut
	return head_model.global_transform * Vector3(-0.036, 0.178, 0.10)

func head_world() -> Vector3:
	return head_pivot.global_position + Vector3(0, 0.17, 0)

# ---------------------------------------------------------------- input
func _player_input() -> Dictionary:
	var d := {"move": 0.0, "jump": false, "block": false, "attack": ""}
	for p in inputs:
		d.move += Input.get_axis(p + "_left", p + "_right")
		d.jump = d.jump or Input.is_action_just_pressed(p + "_jump")
		d.block = d.block or Input.is_action_pressed(p + "_block")
		for m in ["jab", "cross", "kick", "upper", "headbutt", "hat", "super"]:
			if Input.is_action_just_pressed(p + "_" + m):
				d.attack = m
	d.move = clampf(d.move, -1.0, 1.0)
	return d

func _cpu_input(dt: float) -> Dictionary:
	ai_t -= dt
	var dist := absf(opponent.position.x - position.x)
	if ai_t <= 0.0:
		ai_t = randf_range(0.18, 0.5)
		ai_block = false
		ai_attack = ""
		ai_jump = false
		ai_move = 0.0
		var r := randf()
		if opponent.state in ["ko", "cine"]:
			pass
		elif meter >= 100.0 and dist < 1.3 and r < 0.6:
			ai_attack = "super"
		elif opponent.state == "attack" and dist < 1.4 and r < 0.4:
			ai_block = true
			ai_t = 0.45
		elif dist > 2.2 and not hat_out and r < 0.35:
			ai_attack = "hat"
		elif dist > 1.1:
			ai_move = facing
			if r < 0.1:
				ai_jump = true
		elif r < 0.12:
			ai_move = -facing
		else:
			var picks := ["jab", "jab", "cross", "kick", "kick", "upper", "headbutt"]
			ai_attack = picks[randi() % picks.size()]
	var d := {"move": ai_move, "jump": ai_jump, "block": ai_block, "attack": ai_attack}
	ai_attack = ""
	ai_jump = false
	return d

# ---------------------------------------------------------------- update
func tick(dt: float) -> void:
	if hitstop > 0.0:
		hitstop -= dt
		_apply_pose(dt * 0.2)
		return
	t += dt
	state_t += dt
	var inp := _cpu_input(dt) if is_cpu else _player_input()
	if opponent.state == "ko" and state != "ko":
		inp = {"move": 0.0, "jump": false, "block": false, "attack": ""}

	match state:
		"ko":
			vel.x = move_toward(vel.x, 0.0, 6.0 * dt) if on_ground else vel.x
		"hit":
			vel.x = move_toward(vel.x, 0.0, 9.0 * dt) if on_ground else vel.x
			if state_t > stun and on_ground:
				_set_state("idle")
		"attack":
			if on_ground:
				vel.x = float(move.get("step", 0.0)) * facing if move.has("step") else move_toward(vel.x, 0.0, 12.0 * dt)
			phase_t += dt
			var phases: Array = move.phases
			if phase in move.hits and hit_phase != phase:
				_try_hit()
			if move.has("spawn") and phase == int(move.spawn) and not spawned:
				spawned = true
				hat_out = true
				hat_thrown.emit(self, (fist["r"] as Node3D).global_position)
			if phase_t >= float(phases[phase][0]):
				phase_t = 0.0
				phase += 1
				if phase >= phases.size():
					_set_state("idle")
		_:
			var a: String = inp.attack
			if a == "super" and meter < 100.0:
				a = ""
			if a == "hat" and hat_out:
				a = ""
			if a == "super" and on_ground:
				meter = 0.0
				vel = Vector3.ZERO
				_set_state("cine")
				super_started.emit(self)
				return
			elif a != "" and a != "super":
				_start_attack(a)
			elif inp.block and on_ground:
				_set_state("block")
				vel.x = 0.0
			else:
				if state == "block":
					_set_state("idle")
				if on_ground:
					vel.x = float(inp.move) * 2.6
					if inp.jump:
						# Street Fighter jump: the arc (up / forward / back) is set at take-off
						vel.y = 6.4
						vel.x = float(inp.move) * 2.9
						on_ground = false
				# no steering in the air

	_physics(dt)
	if flash > 0.0:
		flash = maxf(0.0, flash - dt * 6.0)
	_apply_pose(dt)

func _physics(dt: float) -> void:
	if not on_ground:
		vel.y -= 18.0 * dt
	position += vel * dt
	if position.y <= 0.0:
		position.y = 0.0
		if vel.y < 0.0:
			vel.y = 0.0
		on_ground = true
	else:
		on_ground = false
	position.x = clampf(position.x, -4.2, 4.2)
	var gap := opponent.position.x - position.x
	if absf(gap) < 0.62 and absf(opponent.position.y - position.y) < 1.2 and state != "ko" and opponent.state != "ko":
		var push := (0.62 - absf(gap)) * 0.5 * signf(gap if gap != 0.0 else facing)
		position.x -= push
		opponent.position.x += push
	if state in ["idle", "block"] and on_ground:
		facing = 1.0 if gap >= 0.0 else -1.0
	rotation.y = 0.0 if facing > 0.0 else PI

## Called by main after the super cinematic.
func begin_super() -> void:
	_start_attack("super")

func _set_state(s: String) -> void:
	state = s
	state_t = 0.0

func _start_attack(m: String) -> void:
	move = MOVES[m]
	move_name = m
	phase = 0
	phase_t = 0.0
	hit_phase = -1
	spawned = false
	_set_state("attack")

func _limb_pos() -> Vector3:
	var limb := str(move.limb)
	if move_name == "super":
		limb = "head" if phase == int(move.final) else ("fist_r" if phase % 4 == 1 else "fist_l")
	match limb:
		"fist_l": return (fist["l"] as Node3D).global_position
		"fist_r": return (fist["r"] as Node3D).global_position
		"foot_r": return (foot["r"] as Node3D).global_position
		_: return head_world()

func _try_hit() -> void:
	var o := opponent
	if o.state == "ko":
		return
	var d := (o.position.x - position.x) * facing
	if d <= 0.0 or d > float(move.reach) + 0.15 or absf(o.position.y - position.y) > 0.9:
		return
	hit_phase = phase
	var dmg := float(move.dmg)
	var knock := float(move.knock)
	var launch := float(move.get("launch", 0.0))
	if move.has("final") and phase == int(move.final):
		dmg = float(move.final_dmg)
		knock = float(move.final_knock)
		launch = float(move.final_launch)
	var blocked := o.state == "block" and o.facing == -facing and move_name != "super"
	var pos := _limb_pos()
	pos.z = 0.35
	if blocked:
		o.hp -= dmg * 0.15
		o.vel.x = knock * 0.45 * facing
		o.flash = 0.4
		gain(2.0)
		o.gain(3.0)
	else:
		o.take_hit(dmg, knock * facing, launch)
		if move_name != "super":
			gain(dmg * 1.1)
			o.gain(dmg * 0.6)
	hitstop = 0.07 if not blocked else 0.04
	o.hitstop = hitstop
	hit_landed.emit(self, o, dmg, pos, blocked)

func gain(x: float) -> void:
	meter = minf(100.0, meter + x)

func take_hit(dmg: float, knock: float, launch: float) -> void:
	hp = maxf(0.0, hp - dmg)
	flash = 1.0
	vel.x = knock
	if launch > 0.0:
		vel.y = launch
		on_ground = false
	if hp <= 0.0:
		vel.x = knock * 1.6
		vel.y = maxf(vel.y, 3.2)
		on_ground = false
		_set_state("ko")
	else:
		stun = 0.22 + dmg * 0.018
		_set_state("hit")

func reset(x: float) -> void:
	hp = 100.0
	position = Vector3(x, 0, 0)
	vel = Vector3.ZERO
	on_ground = true
	_set_state("idle")
	flash = 0.0
	body.rotation = Vector3.ZERO

# ---------------------------------------------------------------- pose
func _target() -> Dictionary:
	var tg := GUARD.duplicate()
	var speed := 14.0
	if state == "ko":
		tg.merge(KO, true)
		speed = 7.0
	elif state == "cine":
		tg.merge(FLEX, true)
		tg.crouch = 0.12 + sin(t * 30.0) * 0.008
		speed = 10.0
	elif state == "hit":
		tg.merge(HIT, true)
		speed = 22.0
	elif state == "block":
		tg.merge(BLOCK, true)
		speed = 20.0
	elif state == "attack":
		var phases: Array = move.phases
		tg.merge(phases[mini(phase, phases.size() - 1)][1], true)
		speed = 34.0 if phase <= phases.size() - 2 else 12.0
		if not on_ground and move_name in ["kick", "jab", "cross"]:
			tg.kn_l = -100.0
			tg.hip_l = 60.0
	elif opponent and opponent.state == "ko":
		tg.merge(VICTORY, true)
		tg.crouch = 0.03 + absf(sin(t * 6.0)) * 0.06
		speed = 8.0
	else:
		if not on_ground:
			tg.merge(AIR, true)
		elif absf(vel.x) > 0.1:
			var w := sin(t * 11.0)
			var fwd := vel.x * facing
			tg.hip_r = -14.0 + w * 26.0 * signf(fwd)
			tg.hip_l = 16.0 - w * 26.0 * signf(fwd)
			tg.kn_r = -14.0 - maxf(0.0, -w) * 35.0
			tg.kn_l = -10.0 - maxf(0.0, w) * 35.0
			tg.crouch = 0.05 + absf(w) * 0.03
		else:
			tg.crouch = 0.05 + sin(t * 4.0) * 0.018
			tg.torso = 8.0 + sin(t * 4.0) * 2.0
	blend = speed
	return tg

func pose_only(dt: float) -> void:
	t += dt
	_apply_pose(dt)

func _apply_pose(dt: float) -> void:
	var tg := _target()
	var k := 1.0 - exp(-blend * dt)
	for j in tg:
		pose[j] = lerpf(float(pose.get(j, 0.0)), float(tg[j]), k)
	hips.position.y = 0.9 - float(pose.crouch)
	torso.rotation.z = -deg_to_rad(pose.torso)
	head_pivot.rotation.z = -deg_to_rad(pose.head)
	for s in ["r", "l"]:
		(sh[s] as Node3D).rotation.z = deg_to_rad(pose["sh_" + s])
		(el[s] as Node3D).rotation.z = deg_to_rad(pose["el_" + s])
		(hipj[s] as Node3D).rotation.z = deg_to_rad(pose["hip_" + s])
		(kn[s] as Node3D).rotation.z = deg_to_rad(pose["kn_" + s])
	body.rotation.z = deg_to_rad(pose.fall)
	for m in mats:
		m.emission_enabled = flash > 0.0
		if flash > 0.0:
			m.emission = Color(1, 1, 1)
			m.emission_energy_multiplier = flash * 1.5

## Brian's real glasses: matte black, rounded-rectangle, thick top bar,
## solid bridge, chunky arms. Head-model space (scan: +Z = face, +Y = up).
func _rrect(w: float, h: float, r: float, cy: float, n_per_corner: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cs := [Vector2(w / 2 - r, h / 2 - r), Vector2(-w / 2 + r, h / 2 - r), Vector2(-w / 2 + r, -h / 2 + r), Vector2(w / 2 - r, -h / 2 + r)]
	for c in 4:
		for i in n_per_corner + 1:
			var a := (c + float(i) / n_per_corner) * PI * 0.5
			pts.append(cs[c] + Vector2(cos(a), sin(a)) * r + Vector2(0, cy))
	return pts

func _frame_mesh(w: float, h: float, r: float, top: float, side: float, bot: float, depth: float) -> ArrayMesh:
	var outer := _rrect(w, h, r, 0.0, 6)
	var iw := w - side * 2.0
	var ih := h - top - bot
	var inner := _rrect(iw, ih, maxf(0.001, r - side), (bot - top) * 0.5, 6)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := outer.size()
	var zf := depth * 0.5
	var zb := -depth * 0.5
	for i in n:
		var j := (i + 1) % n
		var o0 := outer[i]
		var o1 := outer[j]
		var i0 := inner[i]
		var i1 := inner[j]
		for q in [
			# front face, back face, outer wall, inner wall
			[Vector3(o0.x, o0.y, zf), Vector3(o1.x, o1.y, zf), Vector3(i1.x, i1.y, zf), Vector3(i0.x, i0.y, zf)],
			[Vector3(o0.x, o0.y, zb), Vector3(i0.x, i0.y, zb), Vector3(i1.x, i1.y, zb), Vector3(o1.x, o1.y, zb)],
			[Vector3(o0.x, o0.y, zb), Vector3(o1.x, o1.y, zb), Vector3(o1.x, o1.y, zf), Vector3(o0.x, o0.y, zf)],
			[Vector3(i0.x, i0.y, zf), Vector3(i1.x, i1.y, zf), Vector3(i1.x, i1.y, zb), Vector3(i0.x, i0.y, zb)]]:
			st.add_vertex(q[0]); st.add_vertex(q[1]); st.add_vertex(q[2])
			st.add_vertex(q[0]); st.add_vertex(q[2]); st.add_vertex(q[3])
	st.generate_normals()
	return st.commit()

func _add_glasses() -> void:
	var g := Node3D.new()
	g.name = "Glasses"
	head_model.add_child(g)
	var frame := StandardMaterial3D.new()
	frame.albedo_color = Color(0.025, 0.025, 0.028)
	frame.roughness = 0.55
	frame.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color(0.75, 0.85, 1.0, 0.10)
	lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lens.roughness = 0.05
	lens.metallic_specular = 1.0
	var W := 0.060      # one lens frame, outside
	var H := 0.046
	var fm := _frame_mesh(W, H, 0.012, 0.0090, 0.0058, 0.0050, 0.007)
	var lm := QuadMesh.new()
	lm.size = Vector2(W - 0.008, H - 0.010)
	for sx in [-1.0, 1.0]:
		var c := Vector3(sx * GL_EYE_X, GL_Y, GL_Z)
		var rim := MeshInstance3D.new()
		rim.mesh = fm
		rim.material_override = frame
		rim.position = c
		rim.rotation_degrees = Vector3(0, sx * 4.0, 0)   # slight wrap around the face
		g.add_child(rim)
		var l := MeshInstance3D.new()
		l.mesh = lm
		l.material_override = lens
		l.position = c + Vector3(0, 0.0007, 0)
		l.rotation_degrees = rim.rotation_degrees
		g.add_child(l)
		# chunky arm from the top outer corner back to the ear
		var arm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.0045, 0.0085, GL_ARM)
		arm.mesh = bm
		arm.material_override = frame
		arm.position = Vector3(sx * (GL_EYE_X + W * 0.5 + 0.004), GL_Y + H * 0.5 - 0.007, GL_Z - GL_ARM * 0.5 - 0.002)
		arm.rotation_degrees = Vector3(0, sx * 3.0, 0)
		g.add_child(arm)
	var bridge := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(GL_EYE_X * 2.0 - W + 0.004, 0.0075, 0.006)
	bridge.mesh = bb
	bridge.material_override = frame
	bridge.position = Vector3(0, GL_Y + H * 0.5 - 0.0095, GL_Z + 0.001)
	g.add_child(bridge)
