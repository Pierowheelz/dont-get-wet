extends Node3D
@export var foot_lift := 0.032
## Player character visual — implements docs/CONTRACTS.md §1.
## Model: MakeHuman/MPFB2 (CC0). Locomotion: CMU motion capture (walk / brisk walk / jog / idle,
## see locomotion.gd), retargeted by tools/mocap/build_clips.sh. Umbrella arm, slump, breathing and
## fists are procedural (walker_pose_modifier.gd) layered on top of the locomotion AnimationTree.

const PoseModifier := preload("res://assets/characters/walker/walker_pose_modifier.gd")
const HAIR_SHADER := preload("res://assets/characters/walker/walker_hair.gdshader")
const Loco := preload("res://assets/characters/walker/locomotion.gd")
const SAD_STRIDE := 0.85   # shorter, shuffling steps when defeated
const BREATH_HZ_QUIET := 0.3   # breaths per second standing rested
const BREATH_HZ_WINDED := 0.8  # ...and out of breath

## Hold the open umbrella in the left fist: get_grip(&"right") is then in the left hand.
@export var umbrella_left := false

@onready var _model: Node3D = $Model
var _skel: Skeleton3D
var _tree: AnimationTree
var _mod: Node  # PoseModifier
var _grip_r: Node3D
var _grip_l: Node3D

var _speed := 0.0
var _run := 0.0
var _run_s := 0.0
var _gait_s := 0.0
var _stopped := false
var _stop_s := 0.0
var _breath_s := 0.0
var _winded := 0.0
var _breath_phase := 0.0
var _mood: StringName = &"normal"
var _sad_s := 0.0
var _raise := 0.0
var _spread := 0.0
var _tilt := 0.0
var _droop := 0.0
var _carry := 0.0
var _aim := 0.0
var _fallen := 0.0
var _wet := 0.0
var _t := 0.0

# material -> {base_color, base_rough, kind}
var _mats: Array[Dictionary] = []


func _ready() -> void:
	_build()


func _build() -> void:
	if _skel != null:
		return
	if _model == null:
		_model = $Model
	_skel = _model.find_child("GeneralSkeleton", true, false) as Skeleton3D

	# Locomotion tree: walk / brisk / jog normalised to a 1 s timeline and phase-locked (all start on
	# a left heel strike), so one TimeScale (= gait cycles per second) drives them with no foot drift.
	_tree = Loco.build_tree(_model, self)

	_mod = PoseModifier.new()
	_mod.name = "PoseModifier"
	_mod.umbrella_left = umbrella_left
	_skel.add_child(_mod)
	_mod.setup(_skel, Loco.ANIMS[&"idle"])
	var rel := Transform3D.IDENTITY
	var n: Node = _skel
	while n != self and n is Node3D:
		rel = (n as Node3D).transform * rel
		n = n.get_parent()
	_mod.char_from_skel = rel

	if umbrella_left:
		_grip_r = _make_grip(&"LeftHand", _mod.grip_lf_offset, "GripRight")
	else:
		_grip_r = _make_grip(&"RightHand", _mod.grip_r_offset, "GripRight")
	_grip_l = _make_grip(&"LeftHand", _mod.grip_l_offset, "GripLeft")
	_setup_materials()
	_apply_params(0.0)


func _make_grip(bone: StringName, offset: Transform3D, grip_name: String) -> Node3D:
	var att := BoneAttachment3D.new()
	att.name = grip_name + "Bone"
	att.bone_name = bone
	_skel.add_child(att)
	var g := Node3D.new()
	g.name = grip_name
	g.transform = offset
	att.add_child(g)
	return g


func _setup_materials() -> void:
	for mi in _skel.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var n := String(m.name).to_lower()
		if n.contains("teeth"):
			m.visible = false  # mouth is closed; avoids teeth poking through the lips
			continue
		for s in m.mesh.get_surface_count():
			var src := m.get_active_material(s) as StandardMaterial3D
			if src == null:
				continue
			var kind := "cloth"
			if n.contains("body"):
				kind = "skin"
			elif n.contains("short02"):
				kind = "hair"
			elif n.contains("eyebrow") or n.contains("eyelash"):
				kind = "lash"
			elif n.contains("high-poly"):
				kind = "eye"
			elif n.contains("shoes"):
				kind = "shoe"
			var mat: Material
			if kind == "cloth":
				var cloth := ShaderMaterial.new()
				cloth.shader = preload("res://src/fx/wet_suit.gdshader")
				cloth.set_shader_parameter("cloth", src.albedo_texture)
				mat = cloth
			elif kind == "hair":
				var sm := ShaderMaterial.new()
				sm.shader = HAIR_SHADER
				sm.set_shader_parameter(&"albedo_tex", src.albedo_texture)
				mat = sm
			else:
				var d := src.duplicate() as StandardMaterial3D
				d.cull_mode = BaseMaterial3D.CULL_BACK
				d.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				match kind:
					"lash":
						d.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
						d.cull_mode = BaseMaterial3D.CULL_DISABLED
					"skin":
						d.roughness = 0.62
					"shoe":
						d.roughness = 0.35
					"eye":
						d.roughness = 0.1
				mat = d
			m.set_surface_override_material(s, mat)
			var base_c := Color.WHITE
			var base_r := 1.0
			if mat is StandardMaterial3D:
				base_c = (mat as StandardMaterial3D).albedo_color
				base_r = (mat as StandardMaterial3D).roughness
			_mats.append({"mat": mat, "kind": kind, "c": base_c, "r": base_r})
	_apply_wetness()


func _apply_wetness() -> void:
	for e in _mats:
		var mat: Material = e.mat
		var w := _wet
		match e.kind:
			"shoe":
				var sm := mat as StandardMaterial3D
				sm.albedo_color = (e.c as Color) * lerpf(1.0, 0.8, w)
				sm.roughness = lerpf(e.r, 0.12, w)
			"skin":
				var sm := mat as StandardMaterial3D
				sm.roughness = lerpf(e.r, 0.42, w)
				sm.metallic_specular = lerpf(0.5, 0.6, w)
			"hair", "cloth":
				(mat as ShaderMaterial).set_shader_parameter(&"wetness", w)


func _process(delta: float) -> void:
	_apply_params(delta)


func _apply_params(delta: float) -> void:
	if _tree == null:
		return
	_t += delta
	var k_fast := 1.0 - exp(-delta * 8.0)
	var k_slow := 1.0 - exp(-delta * 3.0)
	_run_s = lerpf(_run_s, _run, k_fast) if delta > 0.0 else _run
	var idle_target := 1.0 if (_stopped or _speed < 0.05) else 0.0
	_stop_s = lerpf(_stop_s, idle_target, 1.0 - exp(-delta * 5.0)) if delta > 0.0 else idle_target
	# The breathing moves his shoulders, and the open canopy's cover follows his hand: none of it
	# while the umbrella is up.
	var breath_target := (1.0 - _raise) if _stopped else 0.0
	_breath_s = lerpf(_breath_s, breath_target, k_slow) if delta > 0.0 else breath_target
	_breath_phase = fposmod(_breath_phase + delta * lerpf(BREATH_HZ_QUIET, BREATH_HZ_WINDED, _winded), 1.0)
	var sad_target := 1.0 if _mood == &"sad" else 0.0
	_sad_s = lerpf(_sad_s, sad_target, k_slow) if delta > 0.0 else sad_target

	# Gait: pick the clip mix whose natural speed matches, then play it at the cadence that moves
	# the planted foot at exactly the ground speed (no skating). Slow / defeated walking takes
	# shorter steps (the pose modifier shortens the leg swing by the same factor).
	var g_target := Loco.gait_for_speed(_speed)
	_gait_s = lerpf(_gait_s, g_target, k_fast) if delta > 0.0 else g_target
	var stride := Loco.slow_stride(_speed) * lerpf(1.0, SAD_STRIDE, _sad_s * (1.0 - _run_s))
	var cycle_m: float = Loco.cycle_length(_gait_s) * stride
	var cps := maxf(_speed, 0.0) / cycle_m
	Loco.set_params(_tree, _gait_s, cps, _stop_s)

	_mod.run = _gait_s
	_mod.stride = stride
	_mod.raise = _raise
	_mod.spread = _spread
	_mod.tilt = _tilt
	_mod.droop = _droop
	_mod.carry = _carry
	_mod.aim = _aim
	_mod.fallen = _fallen
	_mod.sad = _sad_s * (1.0 - _run_s)
	_model.position.y = foot_lift   # straighter knees (pose modifier) make the legs a little longer
	_mod.breath = _breath_s
	_mod.winded = _winded
	_mod.breath_phase = _breath_phase
	_mod.time = _t


## Metres travelled per gait cycle at gait position `g` (0 walk .. 1 jog).
static func cycle_length(g: float) -> float:
	return Loco.cycle_length(g)


# --- Contract API (docs/CONTRACTS.md §1) ----------------------------------------------------------

func set_motion(speed_mps: float, run_amount: float) -> void:
	_speed = maxf(speed_mps, 0.0)
	_run = clampf(run_amount, 0.0, 1.0)


func set_stopped(stopped: bool) -> void:
	_stopped = stopped


## 0..1 how out of breath he is: standing stopped, his chest heaves harder and faster with it.
func set_winded(amount: float) -> void:
	_winded = clampf(amount, 0.0, 1.0)


func set_umbrella_pose(raise: float, tilt: float, droop: float) -> void:
	_raise = clampf(raise, 0.0, 1.0)
	_tilt = tilt
	_droop = clampf(droop, 0.0, 1.0)


## 0..1 the furled umbrella carried at the hip like a rifle, tip forward, in the umbrella hand (its
## grip's +Y runs along the shaft toward the tip). An umbrella pose takes over as it rises.
func set_carry(amount: float) -> void:
	_carry = clampf(amount, 0.0, 1.0)


## 0..1 the furled umbrella shouldered and aimed like a rifle along the umbrella pose's tilt (the
## pose's raise brings the arm up; this picks the hold). Aimed behind, he twists round to look.
func set_aim(amount: float) -> void:
	_aim = clampf(amount, 0.0, 1.0)


## 0..1 sprawled: arms flung out and one knee up. The caller lays him on his back.
func set_fallen(amount: float) -> void:
	_fallen = clampf(amount, 0.0, 1.0)


## Umbrella open amount 0..1 (left hand pushes the runner up / pulls it down while it changes).
func set_umbrella_open(open: float) -> void:
	_spread = clampf(open, 0.0, 1.0)


func set_wetness(w: float) -> void:
	_wet = clampf(w, 0.0, 1.0)
	if not _mats.is_empty():
		_apply_wetness()


func set_mood(mood: StringName) -> void:
	_mood = mood


func get_grip(hand: StringName) -> Node3D:
	_build()
	return _grip_r if hand == &"right" else _grip_l
