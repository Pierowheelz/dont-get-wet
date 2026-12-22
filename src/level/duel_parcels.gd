class_name DuelParcels
extends Node3D
## The upgrades of a local deathmatch round: parcels lying about the street, out in the rain where there
## is any nearby, each marked with the umbrella upgrade inside. The first player to walk over one gains
## a tier of it for the rest of the round (Player.tiers). Three lie between the players at the start: one
## on each player's way in and one in the middle to fight over. After that one lands every
## duel_parcel_every_s, while there are fewer than duel_parcels_max, somewhere between the players and
## nearer whoever is wetter.

signal taken(by: Player, upgrade: StringName)

const MapScreen := preload("res://src/ui/map_screen.gd")
const START_AT := [0.25, 0.5, 0.75]   # shares of the way from P1's start to P2's
const TIER_MAX := 3
const REACH := 0.45            # m from a parcel at which a player picks it up
const COMEBACK := 0.25         # share of the players' separation a landing shifts toward a soaked player from a dry one
const SCATTER := 0.25          # share of that separation a landing strays either way...
const SCATTER_MIN := 4.0       # ...and at least this many metres
const PLAYER_CLEAR := 2.5      # m a parcel lands clear of either player,
const PARCEL_CLEAR := 3.0      # of the other parcels,
const GUTTER_CLEAR := 1.0      # and of a gutter's stream
const SEARCH := 10.0           # m either way it looks for a spot out in the rain, before it settles for a covered one
const SEARCH_STEP := 0.5
const SIZE := Vector3(0.38, 0.26, 0.28)

var level: Level
var lying := {}                # upgrade -> the parcel's Node3D; never two of one upgrade at once
var _next := 0.0


## An upgrade's one-word name on the parcels, the players' panels and the menu.
static func label(u: StringName) -> String:
	return String(u).to_upper()


## What an upgrade does for a duellist, on the menu and the pick between rounds.
static func effect(u: StringName) -> String:
	return "Tires you less. Holds firm when shot." if u == &"sturdy" else MapScreen.UPGRADE_INFO[u][1]


func _ready() -> void:
	for share: float in START_AT:
		_land(lerpf(level.player.position.x, level.player2.position.x, share))
	_next = Tun.f("duel_parcel_every_s")


func _physics_process(delta: float) -> void:
	for u: StringName in lying.keys():
		var p := _taker(u)
		if p:
			_take(u, p)
	if lying.size() >= int(Tun.f("duel_parcels_max")):
		return
	_next -= delta
	if _next <= 0.0:
		_next = Tun.f("duel_parcel_every_s")
		if _land(_landing_x()):
			_sound(-10.0, 0.7)


## The nearest player over the parcel who can still use it, or null.
func _taker(u: StringName) -> Player:
	var best: Player = null
	var best_d := REACH
	for p: Player in [level.player, level.player2]:
		var d := absf(p.position.x - lying[u].position.x)
		if d <= best_d and p.wettable() and p.tier(u) < TIER_MAX:
			best = p
			best_d = d
	return best


func _take(u: StringName, p: Player) -> void:
	p.tiers[u] = p.tier(u) + 1
	lying[u].queue_free()
	lying.erase(u)
	_sound(-2.0, 1.0)
	taken.emit(p, u)


func _landing_x() -> float:
	var a := level.player
	var b := level.player2
	var gap := b.position.x - a.position.x
	var toward_b := (b.wet - a.wet) / Tun.f("wet_max") * COMEBACK
	var stray := maxf(absf(gap) * SCATTER, SCATTER_MIN)
	return a.position.x + gap * (0.5 + toward_b) + randf_range(-stray, stray)


## Puts a parcel down at the clear spot nearest x. False if there is nothing left to offer or no room.
func _land(x: float) -> bool:
	var kinds := Run.UPGRADES.filter(func(u: StringName) -> bool:
		return not lying.has(u) and mini(level.player.tier(u), level.player2.tier(u)) < TIER_MAX)
	var at := _clear_spot(x)
	if kinds.is_empty() or is_nan(at):
		return false
	var u: StringName = kinds.pick_random()
	lying[u] = _parcel(u, Vector3(at, level.ground_y(at), Tun.f("player_z")))
	return true


## The spot nearest x that is clear of everything and out in the rain, else the nearest clear one, or NAN.
func _clear_spot(x: float) -> float:
	for rained_on: bool in [true, false]:
		for i in int(SEARCH / SEARCH_STEP) + 1:
			for side: float in [-1.0, 1.0]:
				var at := x + side * i * SEARCH_STEP
				if _is_clear(at) and (not rained_on or level.rain_intensity(at) > 0.0 and not level.is_covered(at)):
					return at
	return NAN


func _is_clear(x: float) -> bool:
	var b := level.player.duel_bounds()
	if x < b.x or x > b.y:
		return false
	for g: float in level.gutters:
		if absf(x - g) < GUTTER_CLEAR:
			return false
	for p: Player in [level.player, level.player2]:
		if absf(x - p.position.x) < PLAYER_CLEAR:
			return false
	for other: Node3D in lying.values():
		if absf(x - other.position.x) < PARCEL_CLEAR:
			return false
	return true


func _parcel(u: StringName, at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	_box(root, SIZE, preload("res://assets/materials/cardboard.tres"))
	var tape := preload("res://assets/materials/trim_red.tres")
	_box(root, Vector3(0.05, SIZE.y + 0.01, SIZE.z + 0.01), tape)
	_box(root, Vector3(SIZE.x + 0.01, SIZE.y + 0.01, 0.05), tape)
	var glow := OmniLight3D.new()
	glow.light_color = UIStyle.AMBER
	glow.light_energy = 1.6
	glow.omni_range = 1.6
	glow.light_volumetric_fog_energy = 0.0
	glow.position = Vector3(0.0, 0.75, 0.3)
	root.add_child(glow)
	# In the world, not on the HUD, so it shows in whichever half of a split view sees the parcel.
	var tag := Label3D.new()
	tag.text = label(u)
	tag.font = UIStyle.F_TITLE
	tag.font_size = 96
	tag.pixel_size = 0.0032
	tag.outline_size = 24
	tag.modulate = UIStyle.AMBER
	tag.outline_modulate = UIStyle.INK
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.position = Vector3(0.0, 0.62, 0.0)
	root.add_child(tag)
	return root


func _box(root: Node3D, size: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position.y = SIZE.y * 0.5
	root.add_child(mi)


func _sound(db: float, pitch: float) -> void:
	if level.audio:
		level.audio.play("token", db, pitch)
