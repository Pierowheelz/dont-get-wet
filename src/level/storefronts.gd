extends RefCounted
## Window dressing is chosen by business. The building kit still supplies the upper floors.
## A shop's status is authored in the street plan, never rolled when the street loads.

const CLOSED := ["boarded", "shuttered", "shop_dark"]
const WEAR := preload("res://assets/textures/worn_plaster_wall/worn_plaster_wall_diff_wide.jpg")
const SIGNS := {"DINER": "diner", "BARBER": "barber", "LAUNDROMAT": "laundromat",
	"NEWS": "newsstand", "PAWN": "pawn", "HARDWARE": "hardware", "DRUGS": "drugs"}
const TRADES := {
	"cinema": ["BIJOU", "RIALTO", "STARLITE"],
	"umbrella": ["THORNE & SONS"],
	"television": ["RADIO & TV", "ZENITH TV", "TELEVISIONS", "TELEVISORS", "RADIO", "HI-FI", "VISION"],
	"florist": ["FLORIST", "FLOWERS"],
	"barber": ["BARBER"],
	"laundromat": ["LAUNDRY", "LAUNDROMAT", "LAUNDERETTE", "DRY CLEANERS"],
	"newsstand": ["NEWS", "NEWSAGENCY", "KIOSK", "RECORDS", "CIGARS"],
	"pawn": ["PAWN", "SECOND HAND"],
	"arcade": ["ARCADE", "PINBALL", "SKEE-BALL", "TOKENS", "CASINO", "BOWL", "BOWL-O-RAMA", "LASER LANES"],
	"lobby": ["VACANCY", "ROOMS", "JET TRAVEL", "AIR TRAVEL", "JET-SET TRAVEL", "SPACE TOURS", "TICKETS"],
	"diner": ["ESPRESSO", "SODA", "MALT SHOP", "TEA ROOM", "DINING ROOMS", "AUTOMAT", "MILK BAR", "LUNCH", "ORBIT GRILL", "DELI"],
	"retail": ["GROCERY", "CANDY", "DRUGS", "THE EMPORIUM", "GIFTS", "GENERAL STORE", "PHARMACY", "BUBBLE MALL"],
}


static func trade(sign_text: String, retro: bool) -> String:
	for tag: String in TRADES:
		if sign_text in TRADES[tag]:
			return tag
	if sign_text.contains("HOTEL") or sign_text.contains("MOTEL") or sign_text.ends_with("OFFICE"):
		return "lobby"
	if sign_text.ends_with("DINER") or sign_text.ends_with("BURGER") or sign_text.ends_with("CAFE"):
		return "diner"
	if retro:
		if sign_text.ends_with("BAR") or sign_text.contains("LOUNGE") or sign_text in ["COCKTAILS", "MARTINIS", "TIKI"]:
			return "noodle"
		if sign_text in ["DISCO", "NITE CLUB", "ZAP", "CYBER", "GAMES", "LASER LANES", "JUKEBOX"]:
			return "arcade"
		if sign_text in ["SYNTH", "ROBOTS", "VOLT", "SPARES", "COIL", "TUBES", "RADAR", "PLASMA"]:
			return "parts"
		return ["retail", "parts", "lobby", "cafe"][sign_text.hash() % 4]
	return "retail"


static func module(b: LevelBuilder, text: String, w: float) -> Dictionary:
	var retro := is_same(b.kit, b._kits.get("retro"))
	var tag := trade(text, retro)
	var best := {}
	var distance := INF
	for m: Dictionary in b.shop_modules:
		if tag not in m["tags"]:
			continue
		var d := absf(w - float(m["width"]))
		if d < distance or (is_equal_approx(d, distance) and m["style"] == "display"):
			distance = d
			best = m
	return best


## Change instance surfaces only. A shared mesh may also be in the title screen or a prebuilt street.
static func dress(b: LevelBuilder, n: Node3D, style: String, m: Dictionary) -> void:
	var closed := style in CLOSED
	var barber: bool = "barber" in m["tags"]
	var worn: bool = barber or b.data.get("aesthetic") not in ["neon", "modern"]
	for lamp: OmniLight3D in n.find_children("*", "OmniLight3D", true, false):
		if closed:
			lamp.visible = false
		elif worn:
			lamp.light_energy *= 0.60
			lamp.omni_range *= 0.69
			if barber:
				# The single working pendant sits above the middle chair.
				lamp.position = Vector3(0, -0.39, -0.82)
				lamp.omni_range = 2.85
				lamp.light_color = Color(1.0, 0.71, 0.41)
	if style == "shop_lit":
		# Light the near faces of the merchandise as well as the back wall.
		var spill := OmniLight3D.new()
		spill.position = Vector3(float(m["width"]) * 0.45, 1.85, 0.35)
		spill.light_color = Color(0.59, 0.83, 1.0) if "television" in m["tags"] else Color(1, 0.76, 0.50)
		spill.light_energy = 0.52 if barber else (0.65 if worn else 1.25)
		spill.omni_range = 3.8
		spill.light_volumetric_fog_energy = 0.18
		spill.light_specular = 0.85 if worn else 0.32
		n.add_child(spill)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat == null:
				continue
			if closed and mat.emission_enabled:
				var key := "unlit_" + mat.resource_name
				if not b._mats.has(key):
					var off := mat.duplicate() as StandardMaterial3D
					off.emission_enabled = false
					b._mats[key] = off
				mi.set_surface_override_material(i, b._mats[key])
			elif worn and mat.resource_name == "glass_lit":
				if not b._mats.has("shop_grime"):
					var glass := ShaderMaterial.new()
					glass.shader = preload("res://src/fx/shop_grime.gdshader")
					glass.set_shader_parameter("wear", WEAR)
					b._mats["shop_grime"] = glass
				mi.set_surface_override_material(i, b._mats["shop_grime"])
			elif worn and (mat.resource_name.begins_with("interior_") or mat.resource_name == "lamp_bulb"):
				var key := "aged_" + mat.resource_name
				if not b._mats.has(key):
					var aged := mat.duplicate() as StandardMaterial3D
					aged.emission_energy_multiplier *= 0.42 if mat.resource_name == "lamp_bulb" else 0.23
					aged.albedo_color *= Color(0.83, 0.75, 0.64)
					b._mats[key] = aged
				mi.set_surface_override_material(i, b._mats[key])
			elif mat.resource_name == "posters" and "cinema" in m["tags"]:
				var lit := mat.duplicate() as StandardMaterial3D
				lit.emission_enabled = true
				lit.emission_texture = lit.albedo_texture
				lit.emission_energy_multiplier = 0.38 if worn else 0.68
				mi.set_surface_override_material(i, lit)
			elif mat.resource_name == "panel_glow" and m["style"] == "display":
				var screen := ShaderMaterial.new()
				screen.shader = preload("res://src/fx/shop_display.gdshader")
				screen.set_shader_parameter("barber", barber)
				screen.set_shader_parameter("power", 0.48 if worn else 1.35)
				mi.set_surface_override_material(i, screen)


static func painted_sign(b: LevelBuilder, x: float, w: float, text: String, style: String) -> bool:
	var id: String = SIGNS.get(text, "")
	if id == "" or b._sign_under_deck(x, w) or (b.track and b.track.railway()):
		return false
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://src/fx/painted_sign.gdshader")
	mat.set_shader_parameter("lettering", load("res://assets/textures/signs/sign_%s.png" % id))
	mat.set_shader_parameter("wear", WEAR)
	if style == "shop_lit":
		mat.set_shader_parameter("glow", 0.39)
	var face := QuadMesh.new()
	face.size = Vector2(minf(w - 0.78, 4.7), 0.68)
	face.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = face
	mi.position = Vector3(x + w * 0.5, 3.5, LevelBuilder.SIGN_Z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.root.add_child(mi)
	b._sign_rects.append(Rect2(Vector2(mi.position.x, 3.5) - face.size * 0.5, face.size))
	return true


## Retrofit the old displays with a double tube and chrome edge toward the centre.
static func neon_trim(b: LevelBuilder, x: float, w: float) -> void:
	var col: Color = b.NEON_COLORS[b._lot_hash(x, "tubes") % b.NEON_COLORS.size()]
	var tube := b._neon_mat(col.lightened(0.19), 2.9)
	var steel := b._mat("display_chrome", Color(0.72, 0.78, 0.81), 0.17, 0.85)
	var sts := {}
	for end: float in [x+0.18, x+w-0.18]:
		ModernBuilder.cyl(sts, steel, Vector3(end,0,0.14), Vector3(end,3.06,0.14), 0.086)
		ModernBuilder.cyl(sts, tube, Vector3(end,0.27,0.23), Vector3(end,2.93,0.23), 0.023)
	for y: float in [3.14, 3.85]:
		ModernBuilder.cyl(sts, tube, Vector3(x+0.26,y,0.11), Vector3(x+w-0.26,y,0.11), 0.021)
	RoadsideBuilder._commit(b, sts)
