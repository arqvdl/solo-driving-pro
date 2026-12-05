extends Node3D
## SOLO DRIVING PRO — endless red-sunset desert highway, Traffic-Racer style.
## States: MENU / GARAGE / GAME(endless|free) / PAUSE / RESULTS.
## Player & traffic cars: imported models via CarFactory (detailed multi-part fallback).

const SEG_LEN := 60.0
const SEG_COUNT := 9
const LANES := [-5.25, -1.75, 1.75, 5.25]  # 4 lanes, road half-width 7
const ROAD_HALF := 7.0

var state = "menu"
var mode = "endless"  # or "free"
var camera: Camera3D
var world_env: WorldEnvironment
var player: Dictionary = {}
var player_root: Node3D
var speed = 0.0        # m/s
var steer = 0.0
var lateral = 0.0
var distance = 0.0
var run_cash = 0
var dist_cash_f = 0.0
var bonus_cash = 0
var near_count = 0
var max_combo_mult = 1.0
var countdown = 0.0
var combo = 0
var combo_timer = 0.0
var elapsed = 0.0
var crashed = false
var cam_mode = 0  # 0 chase, 1 hood
var segments: Array = []
var traffic: Array = []  # {root, lane:int, speed:float, z:float, passed:bool, near_done:bool}
var next_seg_z = 0.0
var garage_car_root: Node3D
var garage_angle = 0.0
var touch = {"left":false,"right":false,"gas":false,"brake":false}
var engine_player: AudioStreamPlayer
var engine_on = false
var shot_mode = false
var shot_frames = 0

# UI refs
var ui: CanvasLayer
var hud: Control
var menu_ui: Control
var garage_ui: Control
var pause_ui: Control
var results_ui: Control
var settings_ui: Control
var hud_speed: Label
var hud_cash: Label
var hud_dist: Label
var hud_combo: Label
var hud_msg: Label
var menu_cash: Label
var garage_name: Label
var garage_stats: Label
var garage_price: Label
var garage_act_btn: Button
var garage_up_btns: Dictionary = {}
var results_sum: Label
var cockpit: Node3D
var steer_wheel: Node3D
var font_reg: FontFile
var font_bold: FontFile

func fa(v) -> String: return GameState.fa_num(v)

func _ready() -> void:
	font_reg = load("res://fonts/Vazirmatn-Regular.ttf")
	font_bold = load("res://fonts/Vazirmatn-Bold.ttf")
	_build_environment()
	_build_player()
	_build_cockpit()
	_build_segments()
	_build_audio()
	_build_ui()
	_show_menu()
	if "--shot" in OS.get_cmdline_user_args() or "--shot" in OS.get_cmdline_args():
		shot_mode = true
		_start_game("endless")

# ---------------- environment: red-sunset desert ----------------
func _build_environment() -> void:
	var we = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky = Sky.new()
	var sm = ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.02, 0.04, 0.16)       # navy
	sm.sky_horizon_color = Color(0.85, 0.3, 0.18)   # red-orange band
	sm.ground_bottom_color = Color(0.15, 0.05, 0.05)
	sm.ground_horizon_color = Color(0.7, 0.25, 0.15)
	sm.sun_angle_max = 16.0
	sm.sun_curve = 0.08
	sm.sky_curve = 0.15
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.4, 0.58)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.92
	env.fog_enabled = true
	env.fog_light_color = Color(0.35, 0.12, 0.12)
	env.fog_density = 0.0008
	env.fog_sky_affect = 0.05
	env.glow_enabled = true
	env.glow_intensity = 0.35
	we.environment = env
	add_child(we)
	world_env = we
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-20, -25, 0)
	sun.light_color = Color(1.0, 0.45, 0.3)
	sun.light_energy = 1.12
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	add_child(sun)
	# cool fill from behind/above the camera so car rears & houses are not crushed black / blown out
	var fill = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-35, 165, 0)
	fill.light_color = Color(0.55, 0.65, 0.95)
	fill.light_energy = 0.42
	fill.shadow_enabled = false
	add_child(fill)
	# far backdrop ground so the horizon is land (not sky) out to the mountains
	var bg = MeshInstance3D.new()
	var bpm = PlaneMesh.new(); bpm.size = Vector2(2400, 2400)
	bg.mesh = bpm
	bg.position = Vector3(0, -0.09, -500)
	bg.material_override = _mat(Color(0.5, 0.26, 0.14))
	add_child(bg)
	_build_mountains()
	# giant red sun disc + controlled glow (radial gradient), low on the horizon
	var disc = MeshInstance3D.new()
	var qm = QuadMesh.new(); qm.size = Vector2(620, 620)
	disc.mesh = qm
	var grad = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 0.58, 0.8, 1.0])
	grad.colors = PackedColorArray([Color(1, 0.2, 0.08, 1), Color(1, 0.18, 0.07, 1), Color(1, 0.35, 0.1, 0.30), Color(1, 0.45, 0.15, 0.09), Color(1, 0.5, 0.2, 0)])
	var gt = GradientTexture2D.new()
	gt.gradient = grad; gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256; gt.height = 256
	var dm = StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_texture = gt
	dm.emission_enabled = true; dm.emission = Color(1, 0.3, 0.1); dm.emission_energy_multiplier = 2.4
	dm.disable_fog = true
	dm.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	disc.material_override = dm
	disc.name = "SunDisc"
	add_child(disc)
	camera = Camera3D.new()
	camera.fov = 72.0
	camera.far = 900.0
	add_child(camera)
	camera.current = true

func _sun_disc() -> MeshInstance3D: return get_node("SunDisc") as MeshInstance3D

# navy mountain silhouettes ringing the horizon (imported Quaternius ranges, dark-tinted)
func _build_mountains() -> void:
	_add_mountain("res://assets/props/mountains_quaternius.glb", Vector3(-300, 0, -430), 380.0, 85.0)
	_add_mountain("res://assets/props/mountain_group_quaternius.glb", Vector3(290, 0, -450), 360.0, 75.0)
	_add_mountain("res://assets/props/mountains_quaternius.glb", Vector3(-40, 0, -500), 300.0, 55.0)
	_add_mountain("res://assets/props/mountain_group_quaternius.glb", Vector3(-430, 0, -260), 320.0, 70.0)
	_add_mountain("res://assets/props/mountains_quaternius.glb", Vector3(430, 0, -260), 320.0, 70.0)

func _add_mountain(path: String, pos: Vector3, target_w: float, target_h: float) -> void:
	var inst = _import_prop(path, 1.0)
	if inst == null: return
	var aabb = CarFactory._combined_aabb(inst)
	if aabb.size.x < 0.01 or aabb.size.y < 0.01: return
	inst.scale = Vector3(target_w / aabb.size.x, target_h / aabb.size.y, target_w / aabb.size.x)
	var a2 = CarFactory._combined_aabb(inst)
	inst.position = pos + Vector3(-(a2.position.x + a2.size.x * 0.5), -a2.position.y - 2.0, -(a2.position.z + a2.size.z * 0.5))
	var dark = _mat(Color(0.045, 0.055, 0.14), 1.0)
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED  # true silhouette against the sky band
	var stack: Array = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			(cur as MeshInstance3D).material_override = dark
		for c in cur.get_children(): stack.push_back(c)
	add_child(inst)

# ---------------- cockpit (hood camera view) ----------------
# Round-3 rebuild: camera-local rig (cockpit is a child of the camera, which sits
# at the driver's head). Wheel is IN FRONT of the dash face (it was behind/inside
# it, hence the sunken sliver), big (0.40 m rim) and centre-low; dash is a low
# band; mirror face sits in FRONT of its frame (it was behind it = black slab).
func _build_cockpit() -> void:
	cockpit = Node3D.new()
	camera.add_child(cockpit)
	var dark = _mat(Color(0.06, 0.06, 0.08), 0.85)
	var dark2 = _mat(Color(0.12, 0.12, 0.15), 0.7)
	# interior trim is UNSHADED near-black: the sunset sun + cool fill otherwise paint
	# the pillars/dash warm brown (they are inside the cabin, in shadow)
	var trim = _mat(Color(0.05, 0.05, 0.06), 0.9); trim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var trim2 = _mat(Color(0.09, 0.09, 0.105), 0.9); trim2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# dashboard: low dark band across the bottom — top pad + face, both BEHIND the wheel
	_box(cockpit, Vector3(2.6, 0.08, 0.60), Vector3(0, -0.53, -1.05), trim2)  # top pad (short+low: dash band stays under ~25% of frame height)
	_box(cockpit, Vector3(2.6, 0.42, 0.18), Vector3(0, -0.72, -0.86), trim)   # face
	# instrument cluster glow on the dash face, in the sightline through the rim
	_box(cockpit, Vector3(0.48, 0.18, 0.03), Vector3(-0.16, -0.45, -0.755), _mat(Color(0.04, 0.16, 0.18), 0.4, 0, 1.4, Color(0.2, 0.9, 0.95)))
	_box(cockpit, Vector3(0.34, 0.10, 0.032), Vector3(-0.16, -0.45, -0.758), _mat(Color(0.05, 0.25, 0.28), 0.4, 0, 1.8, Color(0.35, 0.95, 1.0)))
	# small centre info screen for dash detail
	_box(cockpit, Vector3(0.26, 0.12, 0.03), Vector3(0.28, -0.48, -0.755), _mat(Color(0.07, 0.06, 0.12), 0.4, 0, 0.7, Color(0.35, 0.28, 0.8)))
	# windshield frame: top bar + A-pillars framing BOTH sides
	_box(cockpit, Vector3(2.5, 0.07, 0.07), Vector3(0, 0.60, -0.98), trim)
	var pl = _box(cockpit, Vector3(0.08, 1.30, 0.08), Vector3(-1.06, 0.08, -0.98), trim); pl.rotation.z = deg_to_rad(-15)
	var pr = _box(cockpit, Vector3(0.08, 1.30, 0.08), Vector3(1.06, 0.08, -0.98), trim); pr.rotation.z = deg_to_rad(15)
	# rear-view mirror: stalk + dark frame + lighter reflective face in front of the frame
	_box(cockpit, Vector3(0.03, 0.10, 0.03), Vector3(0, 0.535, -0.95), trim)
	_box(cockpit, Vector3(0.38, 0.13, 0.035), Vector3(0, 0.44, -0.92), trim)
	_box(cockpit, Vector3(0.34, 0.095, 0.012), Vector3(0, 0.44, -0.898), _mat(Color(0.52, 0.63, 0.78), 0.08, 0.7, 0.5, Color(0.3, 0.38, 0.5)))
	# steering wheel: 0.40 m rim ~0.48 m ahead of the camera, centre-low, on a pivot
	var wheel_pivot = Node3D.new()
	wheel_pivot.position = Vector3(-0.12, -0.22, -0.48)
	cockpit.add_child(wheel_pivot)
	var tilt = Node3D.new()
	tilt.rotation_degrees = Vector3(68, 0, 0)  # torus lies in XZ; tilt its axis toward the driver
	wheel_pivot.add_child(tilt)
	steer_wheel = Node3D.new()  # spins around the wheel's own axis (local Y inside the tilt)
	tilt.add_child(steer_wheel)
	var rim = MeshInstance3D.new()
	var tm = TorusMesh.new(); tm.inner_radius = 0.155; tm.outer_radius = 0.20; tm.rings = 32; tm.ring_segments = 12
	rim.mesh = tm
	rim.material_override = dark
	steer_wheel.add_child(rim)
	for a in [0.0, 90.0, 270.0]:  # spokes: down / right / left
		var sp = _box(steer_wheel, Vector3(0.17, 0.028, 0.045), Vector3(sin(deg_to_rad(a)) * 0.082, 0, cos(deg_to_rad(a)) * 0.082), dark2)
		sp.rotation.y = deg_to_rad(a)
	_cyl(steer_wheel, 0.055, 0.055, 0.06, Vector3.ZERO, dark2, Vector3.ZERO, 16)
	# steering column from the hub down toward the dash
	var col = _box(cockpit, Vector3(0.07, 0.07, 0.34), Vector3(-0.12, -0.30, -0.64), trim)
	col.rotation.x = deg_to_rad(-18)
	# painted hood visible over the dash, centre-bottom beyond it
	var hood_mi = _box(cockpit, Vector3(1.78, 0.06, 1.9), Vector3(0, -0.47, -2.0), _mat(_paint_color(), 0.32, 0.45))
	hood_mi.rotation.x = deg_to_rad(3)
	cockpit.visible = false

# ---------------- materials / prop helpers ----------------
func _mat(c: Color, rough := 0.9, metal := 0.0, e := 0.0, ec := Color(0,0,0)) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c; m.roughness = rough; m.metallic = metal
	if e > 0.0: m.emission_enabled = true; m.emission = ec; m.emission_energy_multiplier = e
	return m

func _box(parent: Node, size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var bm = BoxMesh.new(); bm.size = size
	mi.mesh = bm; mi.position = pos; mi.rotation = rot
	if material: mi.material_override = material
	parent.add_child(mi)
	return mi

func _cyl(parent: Node, rt: float, rb: float, h: float, pos: Vector3, material: Material, rot := Vector3.ZERO, segs := 10) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var cm = CylinderMesh.new(); cm.top_radius = rt; cm.bottom_radius = rb; cm.height = h; cm.radial_segments = segs
	mi.mesh = cm; mi.position = pos; mi.rotation = rot
	if material: mi.material_override = material
	parent.add_child(mi)
	return mi

# ---------------- road segments with desert village props ----------------
func _build_segments() -> void:
	for i in SEG_COUNT:
		var seg = _make_segment(i)
		seg.position.z = -i * SEG_LEN
		add_child(seg)
		segments.append(seg)
	next_seg_z = -SEG_COUNT * SEG_LEN

func _make_segment(idx: int) -> Node3D:
	var seg = Node3D.new()
	var rng = RandomNumberGenerator.new()
	rng.seed = int(idx * 7919 + 13)
	# ground (sand)
	var ground = MeshInstance3D.new()
	var pm = PlaneMesh.new(); pm.size = Vector2(240, SEG_LEN)
	ground.mesh = pm
	ground.position = Vector3(0, -0.05, -SEG_LEN/2)
	var gm = _mat(Color(0.9, 0.82, 0.7))
	if ResourceLoader.exists("res://assets/textures/Ground037_1K-JPG/Ground037_1K-JPG_Color.jpg"):
		gm.albedo_texture = load("res://assets/textures/Ground037_1K-JPG/Ground037_1K-JPG_Color.jpg")
		gm.uv1_scale = Vector3(30, 8, 1)
	ground.material_override = gm
	seg.add_child(ground)
	# asphalt
	var am = _mat(Color(0.62,0.62,0.66), 0.6)
	if ResourceLoader.exists("res://assets/textures/Asphalt012_1K-JPG/Asphalt012_1K-JPG_Color.jpg"):
		am.albedo_texture = load("res://assets/textures/Asphalt012_1K-JPG/Asphalt012_1K-JPG_Color.jpg")
		am.uv1_scale = Vector3(2, 10, 1)
	_box(seg, Vector3(ROAD_HALF*2+1.5, 0.1, SEG_LEN), Vector3(0, 0.0, -SEG_LEN/2), am)
	# lane dashes
	for lane_x in [-3.5, 0.0, 3.5]:
		for d in range(0, int(SEG_LEN), 6):
			_box(seg, Vector3(0.22, 0.02, 2.6), Vector3(lane_x, 0.06, -d - 2.0), _mat(Color(0.95,0.9,0.8), 0.8, 0, 0.4, Color(1,0.95,0.85)))
	# edge lines
	_box(seg, Vector3(0.3, 0.02, SEG_LEN), Vector3(-ROAD_HALF-0.4, 0.06, -SEG_LEN/2), _mat(Color(0.95,0.4,0.2), 0.8, 0, 0.5, Color(1,0.3,0.1)))
	_box(seg, Vector3(0.3, 0.02, SEG_LEN), Vector3(ROAD_HALF+0.4, 0.06, -SEG_LEN/2), _mat(Color(0.95,0.4,0.2), 0.8, 0, 0.5, Color(1,0.3,0.1)))
	# props both sides: 3-4 per side per 60 m segment (QA must-fix 9) — clustered village feel
	for side in [-1.0, 1.0]:
		for k in 3:
			var pz = -(4.0 + k * 19.0 + rng.randf() * 11.0)
			var pick = rng.randi_range(0, 6)
			if pick <= 1:  # houses clustered at x ±11..18, fences between them
				_prop_house(seg, Vector3(side * (11.5 + rng.randf() * 6.0), 0, pz), rng)
				_prop_fence(seg, Vector3(side * 9.8, 0, pz + rng.randf_range(3.0, 6.0)), rng)
			elif pick == 2:
				_prop_cactus(seg, Vector3(side * (12.0 + rng.randf() * 18.0), 0, pz), rng)
			elif pick == 3:
				_prop_rock(seg, Vector3(side * (11.0 + rng.randf() * 20.0), 0, pz), rng)
			elif pick == 4:
				_prop_sign(seg, Vector3(side * 9.2, 0, pz), rng)
			elif pick == 5:
				_prop_cactus(seg, Vector3(side * (10.0 + rng.randf() * 8.0), 0, pz), rng)
				_prop_rock(seg, Vector3(side * (16.0 + rng.randf() * 14.0), 0, pz - 5.0), rng)
			else:
				_prop_house(seg, Vector3(side * (13.0 + rng.randf() * 5.0), 0, pz), rng)
		# one billboard per segment max, pushed out to ±15 and shrunk (QA nice)
		if idx % 3 == 1:
			_prop_billboard(seg, Vector3(side * 15.0, 0, -SEG_LEN * (0.25 + 0.5 * rng.randf())), rng)
		# streetlight every segment alternating sides
		var lx = (9.0 if idx % 2 == 0 else -9.0)
		_prop_streetlight(seg, Vector3(lx, 0, -SEG_LEN*0.5))
	return seg

func _prop_sign(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop(["res://assets/props/kenney_sign_warning.glb","res://assets/props/kenney_sign_stop.glb","res://assets/props/kenney_sign_street.glb"][rng.randi_range(0,2)], 4.5)
	if imp:
		imp.position = pos
		imp.rotation.y = 0.0 if pos.x < 0 else PI
		parent.add_child(imp)

func _import_prop(path: String, scl: float) -> Node3D:
	if not ResourceLoader.exists(path): return null
	var res = load(path)
	if res is PackedScene:
		var inst = res.instantiate() as Node3D
		if inst:
			inst.scale = Vector3.ONE * scl
			return inst
	return null

# multiply imported surface albedos so Kenney houses stop blowing out white-pink in the sun
func _tone_down(root: Node, tint: Color) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh:
			var mi = cur as MeshInstance3D
			for s in mi.mesh.get_surface_count():
				var m = mi.mesh.surface_get_material(s)
				if m is StandardMaterial3D:
					var dup = (m as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = Color(dup.albedo_color.r * tint.r, dup.albedo_color.g * tint.g, dup.albedo_color.b * tint.b, dup.albedo_color.a)
					mi.set_surface_override_material(s, dup)
		for c in cur.get_children(): stack.push_back(c)

func _prop_house(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop(["res://assets/props/kenney_house_a.glb","res://assets/props/kenney_house_b.glb","res://assets/props/kenney_house_c.glb"][rng.randi_range(0,2)], 7.0)
	if imp:
		imp.position = pos; imp.rotation.y = (0.0 if pos.x < 0 else PI) + rng.randf_range(-0.2, 0.2)
		_tone_down(imp, Color(0.80, 0.70, 0.62))  # warm sand/gray, away from salmon-pink (round-3)
		parent.add_child(imp)
		return
	var h = Node3D.new(); h.position = pos; h.rotation.y = rng.randf()*0.6 - 0.3
	parent.add_child(h)
	var wall = _mat(Color(0.82, 0.68, 0.5))
	_box(h, Vector3(5, 3, 4.5), Vector3(0, 1.5, 0), wall)
	var roof = _cyl(h, 0.01, 3.6, 1.8, Vector3(0, 3.9, 0), _mat(Color(0.55, 0.18, 0.1)), Vector3.ZERO, 4)
	roof.rotation.y = PI/4
	_box(h, Vector3(0.9, 1.6, 0.1), Vector3(0, 0.8, -2.28), _mat(Color(0.3, 0.16, 0.08)))
	_box(h, Vector3(0.8, 0.8, 0.1), Vector3(-1.5, 1.7, -2.28), _mat(Color(1, 0.75, 0.3), 0.4, 0, 1.6, Color(1, 0.7, 0.25)))
	_box(h, Vector3(0.8, 0.8, 0.1), Vector3(1.5, 1.7, -2.28), _mat(Color(1, 0.75, 0.3), 0.4, 0, 1.6, Color(1, 0.7, 0.25)))

func _prop_cactus(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop("res://assets/props/kenney_cactus_tall.glb" if rng.randi() % 2 == 0 else "res://assets/props/kenney_cactus_short.glb", 3.0)
	if imp:
		imp.position = pos
		parent.add_child(imp)
		return
	var c = Node3D.new(); c.position = pos
	parent.add_child(c)
	var green = _mat(Color(0.12, 0.4, 0.18))
	_cyl(c, 0.32, 0.4, 2.6 + rng.randf(), Vector3(0, 1.4, 0), green, Vector3.ZERO, 10)
	_cyl(c, 0.18, 0.18, 1.1, Vector3(0.65, 1.9, 0), green, Vector3.ZERO, 8)
	_cyl(c, 0.18, 0.18, 0.9, Vector3(-0.6, 1.6, 0), green, Vector3.ZERO, 8)

func _prop_billboard(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop("res://assets/props/kenney_billboard.glb", 0.55)
	if imp:
		imp.position = pos; imp.rotation.y = 0.0 if pos.x < 0 else PI
		parent.add_child(imp)
		return
	var b = Node3D.new(); b.position = pos
	parent.add_child(b)
	_cyl(b, 0.15, 0.15, 4.5, Vector3(0, 2.25, 0), _mat(Color(0.3,0.3,0.32), 0.6, 0.5))
	var board = _box(b, Vector3(4.0, 1.6, 0.15), Vector3(0, 4.6, 0), _mat(Color(0.9, 0.35, 0.12), 0.7, 0, 0.7, Color(0.95, 0.3, 0.1)))
	board.rotation.y = 0.0 if pos.x < 0 else PI

func _prop_fence(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop("res://assets/props/kenney_fence.glb", 6.0)
	if imp:
		imp.position = pos
		parent.add_child(imp)
		return
	var f = Node3D.new(); f.position = pos
	parent.add_child(f)
	var wood = _mat(Color(0.4, 0.25, 0.12))
	for i in 6:
		_box(f, Vector3(0.12, 1.0, 0.12), Vector3(i * 1.1 - 2.75, 0.5, 0), wood)
	_box(f, Vector3(6.0, 0.12, 0.08), Vector3(0, 0.75, 0), wood)
	_box(f, Vector3(6.0, 0.12, 0.08), Vector3(0, 0.35, 0), wood)

func _prop_rock(parent: Node, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var imp = _import_prop("res://assets/props/kenney_rock_large.glb", 3.0)
	if imp:
		imp.position = pos
		parent.add_child(imp)
		return
	var r = MeshInstance3D.new()
	var sm = SphereMesh.new(); sm.radius = 0.8 + rng.randf(); sm.height = sm.radius * 1.4; sm.radial_segments = 7; sm.rings = 4
	r.mesh = sm; r.position = pos + Vector3(0, 0.3, 0)
	r.material_override = _mat(Color(0.45, 0.22, 0.13))
	parent.add_child(r)

func _prop_streetlight(parent: Node, pos: Vector3) -> void:
	var imp = _import_prop("res://assets/props/kenney_streetlight_square.glb", 7.0)
	if imp:
		imp.position = pos
		parent.add_child(imp)
		return
	var s = Node3D.new(); s.position = pos
	parent.add_child(s)
	_cyl(s, 0.09, 0.12, 5.5, Vector3(0, 2.75, 0), _mat(Color(0.2,0.2,0.22), 0.5, 0.6))
	var dir = -1.0 if pos.x > 0 else 1.0
	_box(s, Vector3(1.6, 0.1, 0.1), Vector3(dir * 0.75, 5.5, 0), _mat(Color(0.2,0.2,0.22), 0.5, 0.6))
	_box(s, Vector3(0.5, 0.12, 0.3), Vector3(dir * 1.5, 5.45, 0), _mat(Color(1, 0.8, 0.4), 0.4, 0, 2.2, Color(1, 0.75, 0.35)))
	var omni = OmniLight3D.new()
	omni.position = Vector3(dir * 1.5, 5.3, 0)
	omni.light_color = Color(1, 0.72, 0.35); omni.light_energy = 0.7; omni.omni_range = 11.0
	s.add_child(omni)

# ---------------- player & traffic ----------------
func _car_def() -> Dictionary: return GameState.CARS[GameState.selected_car]

func _discover_models(folder: String) -> Array:
	var found = []
	var dir = DirAccess.open(folder)
	if dir:
		var files = dir.get_files()
		files.sort()
		for fn in files:
			if fn.ends_with(".glb") or fn.ends_with(".gltf"):
				found.append(folder + "/" + fn)
	return found

func _models_for_car(idx: int) -> Array:
	for cand in GameState.CARS[idx]["models"]:
		if ResourceLoader.exists(cand):
			return [cand]
	var found = _discover_models("res://assets/cars")
	if not found.is_empty():
		return [found[idx % found.size()]]
	return GameState.CARS[idx]["models"]
func _paint_color() -> Color: return GameState.PAINTS[GameState.car_paint(_car_def()["id"])]["color"]

func _build_player() -> void:
	if player_root: player_root.queue_free()
	var def = _car_def()
	player = CarFactory.build(_models_for_car(GameState.selected_car), _paint_color(), GameState.selected_car >= 3, 4.3, true)
	player_root = player["root"]
	add_child(player_root)
	player_root.position = Vector3(0, 0, 0)

func _traffic_models() -> Array:
	var found: Array = []
	var dir = DirAccess.open("res://assets/traffic")
	if dir:
		for fn in dir.get_files():
			if fn.ends_with(".glb") or fn.ends_with(".gltf") or fn.ends_with(".obj"):
				found.append("res://assets/traffic/" + fn)
	if found.is_empty():
		found = _discover_models("res://assets/cars")
	if found.is_empty():
		for c in GameState.CARS: found.append_array(c["models"])
	return found

# Curated traffic: detailed Quaternius/Kenney variants with true target lengths (m).
# Cars ~4.3-4.6, van/delivery ~5, truck ~7.2, bus capped at 10 (QA must-fix 8).
const TRAFFIC_SPECS = [
	{"p":"res://assets/traffic/sedan2_quaternius.glb","len":4.3},
	{"p":"res://assets/traffic/suv_quaternius.glb","len":4.4},
	{"p":"res://assets/traffic/police_car_quaternius.glb","len":4.3},
	{"p":"res://assets/traffic/sports_car_alt_quaternius.glb","len":4.3},
	{"p":"res://assets/traffic/kenney_sedan.glb","len":4.4},
	{"p":"res://assets/traffic/kenney_taxi.glb","len":4.4},
	{"p":"res://assets/traffic/kenney_suv.glb","len":4.6},
	{"p":"res://assets/traffic/kenney_suv-luxury.glb","len":4.6},
	{"p":"res://assets/traffic/kenney_police.glb","len":4.5},
	{"p":"res://assets/traffic/kenney_van.glb","len":4.8},
	{"p":"res://assets/traffic/kenney_delivery.glb","len":5.2},
	{"p":"res://assets/traffic/kenney_truck.glb","len":7.2},
	{"p":"res://assets/traffic/kenney_firetruck.glb","len":7.5},
	{"p":"res://assets/traffic/bus_polygoogle.glb","len":10.0},
]

func _spawn_traffic(z_ahead: float) -> void:
	var rng = RandomNumberGenerator.new(); rng.randomize()
	var specs: Array = []
	for s in TRAFFIC_SPECS:
		if ResourceLoader.exists(s["p"]): specs.append(s)
	var colors = [Color(0.7,0.7,0.72), Color(0.2,0.3,0.6), Color(0.6,0.1,0.1), Color(0.9,0.75,0.2), Color(0.15,0.5,0.3), Color(0.9,0.9,0.9)]
	var built: Dictionary
	if specs.is_empty():
		built = CarFactory.build(_traffic_models(), colors[rng.randi_range(0, colors.size()-1)], false, 4.3)
	else:
		# weight toward cars: trucks/bus are the last 3 entries, pick them rarely
		var idx = rng.randi_range(0, specs.size() - 1)
		if idx >= specs.size() - 3 and rng.randf() < 0.55:
			idx = rng.randi_range(0, specs.size() - 4)
		var spec = specs[idx]
		built = CarFactory.build([spec["p"]], colors[rng.randi_range(0, colors.size()-1)], false, float(spec["len"]))
	var root: Node3D = built["root"]
	var lane = rng.randi_range(0, 2)
	root.position = Vector3(LANES[lane], 0, -z_ahead)
	add_child(root)
	traffic.append({"root":root,"lane":lane,"speed":rng.randf_range(15.0, 26.0),"passed":false,"wheels":built["wheels"]})

func _clear_traffic() -> void:
	for t in traffic: (t["root"] as Node3D).queue_free()
	traffic.clear()

# ---------------- audio: synthesized engine (default OFF) ----------------
func _build_audio() -> void:
	engine_player = AudioStreamPlayer.new()
	if ResourceLoader.exists("res://assets/sounds/engine_loop_0.wav"):
		var stream = load("res://assets/sounds/engine_loop_0.wav") as AudioStreamWAV
		if stream:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = int(stream.get_length() * stream.mix_rate)
			engine_player.stream = stream
	if engine_player.stream == null:
		var gen = AudioStreamGenerator.new()
		gen.mix_rate = 22050.0; gen.buffer_length = 0.5
		engine_player.stream = gen
	add_child(engine_player)

func _push_engine_audio() -> void:
	if not engine_on or not engine_player.playing: return
	if engine_player.stream is AudioStreamWAV:
		engine_player.pitch_scale = 0.8 + clampf(speed / 70.0, 0.0, 1.0) * 1.4  # DESIGN §8.2: 0.8 -> 2.2
		engine_player.volume_db = -16.0 + clampf(speed / 70.0, 0.0, 1.0) * 6.0
		return
	var pb = engine_player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null: return
	var frames = pb.get_frames_available()
	if frames <= 0: return
	var rpm = 0.25 + (speed / 80.0) * 0.75
	var freq = 55.0 + rpm * 130.0
	var buf = PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		var t = float(i) / 22050.0
		var v = sin(TAU * freq * t) * 0.12 + sin(TAU * freq * 2.0 * t) * 0.05
		buf[i] = Vector2(v, v)
	pb.push_buffer(buf)

# ---------------- UI framework (Persian RTL) ----------------
func _lbl(text: String, size: int, color := Color.WHITE, bold := false) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_override("font", font_bold if bold else font_reg)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _btn(text: String, size := 26) -> Button:
	var b = Button.new()
	b.text = text
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", size)
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.75, 0.16, 0.08, 0.92); sb.corner_radius_top_left = 14; sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14; sb.corner_radius_bottom_right = 14
	sb.content_margin_left = 26; sb.content_margin_right = 26; sb.content_margin_top = 12; sb.content_margin_bottom = 12
	b.add_theme_stylebox_override("normal", sb)
	var sb2 = sb.duplicate() as StyleBoxFlat; sb2.bg_color = Color(0.95, 0.3, 0.12, 1)
	b.add_theme_stylebox_override("hover", sb2)
	b.add_theme_color_override("font_color", Color.WHITE)
	return b

func _panel() -> PanelContainer:
	var pc = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.12, 0.88)
	sb.corner_radius_top_left = 18; sb.corner_radius_top_right = 18; sb.corner_radius_bottom_left = 18; sb.corner_radius_bottom_right = 18
	sb.content_margin_left = 30; sb.content_margin_right = 30; sb.content_margin_top = 22; sb.content_margin_bottom = 22
	pc.add_theme_stylebox_override("panel", sb)
	return pc

func _full(c: Control) -> void:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)

# full-screen translucent dark backdrop so menus read over the 3D scene (QA must-fix 5)
func _dim(parent: Control, a := 0.55) -> void:
	var cr = ColorRect.new()
	cr.color = Color(0.02, 0.02, 0.07, a)
	_full(cr)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(cr)

# VBox truly centered on the full screen (PRESET_CENTER alone starts AT the centre and overflows 720p)
func _center_box(parent: Control, sep := 10) -> VBoxContainer:
	var cc = CenterContainer.new()
	_full(cc)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(cc)
	var v = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(v)
	return v

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	_build_menu(); _build_garage(); _build_hud(); _build_pause(); _build_results(); _build_settings()

func _build_menu() -> void:
	menu_ui = Control.new(); _full(menu_ui); ui.add_child(menu_ui)
	_dim(menu_ui, 0.45)
	var v = _center_box(menu_ui, 10)
	var title = _lbl("SOLO DRIVING PRO", 44, Color(1, 0.55, 0.25), true); v.add_child(title)
	v.add_child(_lbl("رانندگیِ تنها PRO", 26, Color.WHITE, true))
	menu_cash = _lbl("", 20, Color(1, 0.85, 0.3)); v.add_child(menu_cash)
	var b1 = _btn("🏁  شروع رانندگی", 22); b1.pressed.connect(func(): _start_game(GameState.selected_mode)); v.add_child(b1)
	var b2 = _btn("حالت بازی: بی‌پایان" if GameState.selected_mode == "endless" else "حالت بازی: رانندگی آزاد", 22)
	b2.pressed.connect(func():
		GameState.selected_mode = "free" if GameState.selected_mode == "endless" else "endless"
		GameState.save_game()
		b2.text = "حالت بازی: بی‌پایان" if GameState.selected_mode == "endless" else "حالت بازی: رانندگی آزاد")
	v.add_child(b2)
	var b3 = _btn("🚗  گاراژ", 22); b3.pressed.connect(_show_garage); v.add_child(b3)
	var b4 = _btn("⚙️ تنظیمات", 22); b4.pressed.connect(_show_settings); v.add_child(b4)
	v.add_child(_lbl("کلیدها: جهت‌ها / WASD — ترمز: Space — دوربین: C — مکث: Esc", 15, Color(0.8,0.85,1)))

func _build_garage() -> void:
	garage_ui = Control.new(); _full(garage_ui); ui.add_child(garage_ui)
	var strip = ColorRect.new()
	strip.color = Color(0.02, 0.02, 0.07, 0.45)
	strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	strip.size = Vector2(0, 168)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage_ui.add_child(strip)
	var top = VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.position = Vector2(0, 10)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage_ui.add_child(top)
	garage_name = _lbl("", 34, Color(1, 0.7, 0.3), true); top.add_child(garage_name)
	garage_stats = _lbl("", 19); top.add_child(garage_stats)
	garage_price = _lbl("", 21, Color(1, 0.85, 0.3), true); top.add_child(garage_price)
	var row = HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	row.position = Vector2(-205, -128)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage_ui.add_child(row)
	var prev = _btn("◀ قبلی", 22); prev.pressed.connect(func(): _garage_step(-1)); row.add_child(prev)
	garage_act_btn = _btn("انتخاب", 22); garage_act_btn.pressed.connect(_garage_action); row.add_child(garage_act_btn)
	var nxt = _btn("بعدی ▶", 22); nxt.pressed.connect(func(): _garage_step(1)); row.add_child(nxt)
	var prow = HBoxContainer.new()
	prow.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prow.position = Vector2(-204, -58)
	prow.alignment = BoxContainer.ALIGNMENT_CENTER
	prow.add_theme_constant_override("separation", 8)
	prow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage_ui.add_child(prow)
	for i in GameState.PAINTS.size():
		var pb = Button.new()
		pb.custom_minimum_size = Vector2(44, 44)
		pb.text = "●"
		pb.add_theme_font_size_override("font_size", 30)
		pb.add_theme_color_override("font_color", GameState.PAINTS[i]["color"])
		var idx = i
		pb.pressed.connect(func(): _garage_paint(idx))
		prow.add_child(pb)
	var urow = HBoxContainer.new()
	urow.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	urow.position = Vector2(10, -116)
	urow.add_theme_constant_override("separation", 8)
	urow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	garage_ui.add_child(urow)
	for key in ["engine","handling","brake"]:
		var names = {"engine":"موتور","handling":"فرمان","brake":"ترمز"}
		var ub = _btn(names[key] + " ⬆", 17)
		garage_up_btns[key] = ub
		var k = key
		ub.pressed.connect(func(): _garage_upgrade(k))
		urow.add_child(ub)
	var back = _btn("بازگشت", 20)
	back.set_anchors_preset(Control.PRESET_TOP_LEFT)
	back.pressed.connect(_show_menu)
	garage_ui.add_child(back)

func _build_hud() -> void:
	hud = Control.new(); _full(hud); ui.add_child(hud)
	var gauge = Panel.new()
	var gsb = StyleBoxFlat.new()
	gsb.bg_color = Color(0.02, 0.02, 0.06, 0.45)
	gsb.corner_radius_top_left = 16; gsb.corner_radius_top_right = 16; gsb.corner_radius_bottom_left = 16; gsb.corner_radius_bottom_right = 16
	gauge.add_theme_stylebox_override("panel", gsb)
	gauge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	gauge.position = Vector2(12, -228); gauge.size = Vector2(196, 100)
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(gauge)
	hud_speed = _lbl("۰", 52, Color.WHITE, true)
	hud_speed.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hud_speed.position = Vector2(24, -215); hud_speed.size = Vector2(180, 70)
	hud_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(hud_speed)
	var km = _lbl("km/h", 16, Color(0.85,0.9,1))
	km.set_anchors_preset(Control.PRESET_BOTTOM_LEFT); km.position = Vector2(24, -150); km.size = Vector2(180, 26)
	km.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(km)
	hud_cash = _lbl("", 24, Color(1, 0.85, 0.3), true)
	hud_cash.set_anchors_preset(Control.PRESET_TOP_RIGHT); hud_cash.position = Vector2(-320, 14); hud_cash.size = Vector2(310, 36)
	hud.add_child(hud_cash)
	hud_dist = _lbl("", 22, Color.WHITE, true)
	hud_dist.set_anchors_preset(Control.PRESET_TOP_LEFT); hud_dist.position = Vector2(14, 14); hud_dist.size = Vector2(300, 36)
	hud_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(hud_dist)
	hud_combo = _lbl("", 28, Color(1, 0.5, 0.2), true)
	hud_combo.set_anchors_preset(Control.PRESET_CENTER_TOP); hud_combo.position = Vector2(-150, 60); hud_combo.size = Vector2(300, 40)
	hud.add_child(hud_combo)
	hud_msg = _lbl("", 30, Color(1, 0.9, 0.4), true)
	hud_msg.set_anchors_preset(Control.PRESET_CENTER_TOP); hud_msg.position = Vector2(-250, 110); hud_msg.size = Vector2(500, 44)
	hud.add_child(hud_msg)
	# touch controls
	_mk_touch("◀", Control.PRESET_BOTTOM_LEFT, Vector2(24, -110), "left")
	_mk_touch("▶", Control.PRESET_BOTTOM_LEFT, Vector2(140, -110), "right")
	_mk_touch("ترمز", Control.PRESET_BOTTOM_RIGHT, Vector2(-300, -110), "brake")
	_mk_touch("گاز", Control.PRESET_BOTTOM_RIGHT, Vector2(-160, -110), "gas")
	var cam_b = _btn("📷", 22)
	cam_b.set_anchors_preset(Control.PRESET_TOP_RIGHT); cam_b.position = Vector2(-88, 74); cam_b.size = Vector2(64, 52)
	cam_b.pressed.connect(_toggle_camera); hud.add_child(cam_b)
	var pause_b = _btn("⏸", 22)
	pause_b.set_anchors_preset(Control.PRESET_TOP_RIGHT); pause_b.position = Vector2(-88, 12); pause_b.size = Vector2(64, 52)
	pause_b.pressed.connect(_pause_game); hud.add_child(pause_b)

func _mk_touch(text: String, preset: Control.LayoutPreset, pos: Vector2, key: String) -> void:
	var b = _btn(text, 24)
	var sb = (b.get_theme_stylebox("normal") as StyleBoxFlat).duplicate() as StyleBoxFlat
	sb.bg_color = Color(0.75, 0.16, 0.08, 0.5)
	sb.corner_radius_top_left = 22; sb.corner_radius_top_right = 22; sb.corner_radius_bottom_left = 22; sb.corner_radius_bottom_right = 22
	b.add_theme_stylebox_override("normal", sb)
	b.set_anchors_preset(preset); b.position = pos; b.size = Vector2(104, 84)
	b.button_down.connect(func(): touch[key] = true)
	b.button_up.connect(func(): touch[key] = false)
	hud.add_child(b)

func _build_pause() -> void:
	pause_ui = Control.new(); _full(pause_ui); ui.add_child(pause_ui)
	pause_ui.process_mode = Node.PROCESS_MODE_ALWAYS  # buttons must work while the tree is paused
	_dim(pause_ui, 0.6)
	var v = _center_box(pause_ui, 10)
	v.add_child(_lbl("⏸ مکث", 38, Color.WHITE, true))
	var r = _btn("ادامه", 22); r.pressed.connect(_resume_game); v.add_child(r)
	var rs = _btn("شروع دوباره", 22); rs.pressed.connect(func(): get_tree().paused = false; _start_game(mode)); v.add_child(rs)
	var stg = _btn("تنظیمات", 22); stg.pressed.connect(_show_settings); v.add_child(stg)
	var q = _btn("خروج به منو", 22); q.pressed.connect(func(): get_tree().paused = false; _show_menu()); v.add_child(q)

func _build_results() -> void:
	results_ui = Control.new(); _full(results_ui); ui.add_child(results_ui)
	_dim(results_ui, 0.6)
	var v = _center_box(results_ui, 10)
	v.add_child(_lbl("🏁 پایان رانندگی", 38, Color(1, 0.6, 0.25), true))
	results_sum = _lbl("", 26)
	v.add_child(results_sum)
	var again = _btn("دوباره", 22); again.pressed.connect(func(): _start_game(mode)); v.add_child(again)
	var menu = _btn("منوی اصلی", 22); menu.pressed.connect(_show_menu); v.add_child(menu)

# ---------------- state flow ----------------
func _hide_all() -> void:
	for c in [menu_ui, garage_ui, hud, pause_ui, results_ui, settings_ui]:
		if c: c.visible = false

func _show_menu() -> void:
	state = "menu"
	_clear_traffic()
	speed = 0.0; lateral = 0.0
	_build_player()
	if cockpit: cockpit.visible = false
	_hide_all(); menu_ui.visible = true
	menu_cash.text = "🪙 سکه: " + GameState.fa_money(GameState.cash) + "   •   مجموع مسافت: " + fa(int(GameState.total_distance)) + " متر"

var garage_idx = 0
func _show_garage() -> void:
	state = "garage"
	garage_idx = GameState.selected_car
	if player_root: player_root.visible = false  # was blocking the garage camera (QA must-fix 1)
	if cockpit: cockpit.visible = false
	_hide_all(); garage_ui.visible = true
	_refresh_garage()

func _refresh_garage() -> void:
	var def = GameState.CARS[garage_idx]
	var st = GameState.effective_stats(def)
	garage_name.text = def["name"]
	garage_stats.text = "سرعت: " + fa(int(st["top"])) + " km/h (" + fa(int(st["top"] / 28.0 * 2.0) / 2) + "/۱۰)  •  هندلینگ: " + fa(int(st["handling_bar"])) + "/۱۰  •  ترمز: " + fa(int(st["brake_bar"])) + "/۱۰\n۰ تا ۱۰۰: " + fa(int(st["t100"] * 10) / 10.0) + " ثانیه"
	var u = GameState.car_upgrades(def["id"])
	garage_stats.text += "\nارتقا — موتور: " + fa(int(u["engine"])) + "/۵   فرمان: " + fa(int(u["handling"])) + "/۵   ترمز: " + fa(int(u["brake"])) + "/۵"
	var act = garage_act_btn
	if GameState.owned.has(def["id"]):
		garage_price.text = "💰 " + GameState.fa_money(GameState.cash)
		act.text = "✔ انتخاب‌شده" if garage_idx == GameState.selected_car else "انتخاب این ماشین"
	else:
		garage_price.text = "قیمت: " + GameState.fa_money(int(def["price"])) + "   •   موجودی: " + GameState.fa_money(GameState.cash)
		act.text = "🛒 خرید"
	for key in ["engine","handling","brake"]:
		var ub = garage_up_btns.get(key) as Button
		if ub:
			var names = {"engine":"موتور","handling":"فرمان","brake":"ترمز"}
			var lvl = int(u[key])
			ub.text = names[key] + " ⬆ " + (fa(GameState.upgrade_cost(lvl)) if lvl < 5 else "MAX")
	# swap preview car
	if garage_car_root: garage_car_root.queue_free()
	var built = CarFactory.build(_models_for_car(garage_idx), GameState.PAINTS[GameState.car_paint(def["id"])]["color"], garage_idx >= 3)
	garage_car_root = built["root"]
	add_child(garage_car_root)
	garage_car_root.position = Vector3(0, 0, -6)

func _garage_step(d: int) -> void:
	garage_idx = (garage_idx + d + GameState.CARS.size()) % GameState.CARS.size()
	_refresh_garage()

func _garage_action() -> void:
	var def = GameState.CARS[garage_idx]
	if GameState.owned.has(def["id"]):
		GameState.selected_car = garage_idx
	else:
		if GameState.cash >= int(def["price"]):
			GameState.cash -= int(def["price"])
			GameState.owned.append(def["id"])
			GameState.selected_car = garage_idx
		else:
			garage_price.text = "❌ پول کافی نیست! قیمت: " + GameState.fa_money(int(def["price"]))
			return
	GameState.save_game()
	_refresh_garage()

func _garage_paint(idx: int) -> void:
	var def = GameState.CARS[garage_idx]
	GameState.paint_idx[def["id"]] = idx
	GameState.save_game()
	_refresh_garage()

func _garage_upgrade(key: String) -> void:
	var def = GameState.CARS[garage_idx]
	if not GameState.owned.has(def["id"]): return
	var u = GameState.car_upgrades(def["id"])
	var lvl = int(u[key])
	if lvl >= GameState.UPGRADE_MAX: return
	var cost = GameState.upgrade_cost(lvl)
	if GameState.cash < cost: return
	GameState.cash -= cost
	u[key] = lvl + 1
	GameState.upgrades[def["id"]] = u
	GameState.save_game()
	_refresh_garage()

func _start_game(m: String) -> void:
	mode = m
	state = "game"
	crashed = false
	cam_mode = 0
	if cockpit: cockpit.visible = false
	speed = 0.0; lateral = 0.0; distance = 0.0; run_cash = 0; combo = 0; combo_timer = 0.0; elapsed = 0.0; dist_cash_f = 0.0; bonus_cash = 0; near_count = 0; max_combo_mult = 1.0
	_clear_traffic()
	_build_player()
	# reset segments around origin
	for i in segments.size():
		segments[i].position.z = -i * SEG_LEN
	next_seg_z = -SEG_COUNT * SEG_LEN
	if mode == "endless":
		for i in 6:
			_spawn_traffic((55.0 + i * 32.0) if shot_mode else (120.0 + i * 55.0 + randf() * 25.0))
	countdown = 0.0 if shot_mode else 2.1
	_hide_all(); hud.visible = true
	engine_on = bool(GameState.settings.get("engine_on", true))
	if engine_on:
		engine_player.play()
	_flash("🏁 شروع! نزدیک ماشین‌ها رد شو = پول بیشتر")

func _crash() -> void:
	state = "crash"
	Engine.time_scale = 0.3
	await get_tree().create_timer(0.35, true, false, true).timeout
	Engine.time_scale = 1.0
	_end_game("💥 تصادف!")

func _end_game(reason: String) -> void:
	state = "results"
	engine_player.stop(); engine_on = false
	if cockpit: cockpit.visible = false
	if player_root: player_root.visible = true
	if mode == "endless":
		GameState.cash += run_cash
		GameState.total_near_miss += near_count
	GameState.total_distance += distance
	GameState.best_distance = maxf(GameState.best_distance, distance)
	GameState.save_game()
	_hide_all(); results_ui.visible = true
	var sum = results_sum
	var is_record = distance >= GameState.best_distance and distance > 0.0
	sum.text = reason + "\nمسافت: " + fa(int(distance)) + " متر" + ("  🏆 رکورد جدید!" if is_record else "") + "\nرکورد: " + fa(int(GameState.best_distance)) + " متر\nسبقت نزدیک: " + fa(near_count) + "\nبیشترین ضریب: ×" + fa(int(max_combo_mult * 10) / 10.0) + "\nدرآمد مسافت: " + fa(int(dist_cash_f)) + " سکه\nپاداش سبقت: " + fa(bonus_cash) + " سکه\nمجموع: " + GameState.fa_money(run_cash) + "\nموجودی: " + GameState.fa_money(GameState.cash)

func _pause_game() -> void:
	if state != "game": return
	state = "pause"
	hud.visible = false
	pause_ui.visible = true
	get_tree().paused = true

func _resume_game() -> void:
	state = "game"
	pause_ui.visible = false
	hud.visible = true
	get_tree().paused = false

func _toggle_camera() -> void:
	cam_mode = (cam_mode + 1) % 2

func _build_settings() -> void:
	settings_ui = Control.new(); _full(settings_ui); ui.add_child(settings_ui)
	settings_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	_dim(settings_ui, 0.6)
	var v = _center_box(settings_ui, 8)
	v.add_child(_lbl("⚙️ تنظیمات", 32, Color.WHITE, true))
	var defs = [["music_on","موسیقی"],["ambient_on","صدای محیط"],["engine_on","صدای موتور"],["sfx_on","افکت‌ها"],["tilt_on","کنترل با کجی گوشی"],["vibration_on","لرزش هنگام تصادف"]]
	for d in defs:
		var key = d[0]
		var b = _btn(d[1] + ": " + ("روشن" if bool(GameState.settings.get(key, false)) else "خاموش"), 22)
		b.pressed.connect(func():
			GameState.settings[key] = not bool(GameState.settings.get(key, false))
			GameState.save_game()
			b.text = d[1] + ": " + ("روشن" if bool(GameState.settings[key]) else "خاموش"))
		v.add_child(b)
	var qb = _btn("کیفیت گرافیک: " + str(GameState.settings.get("quality","medium")), 22)
	qb.pressed.connect(func():
		var order = ["low","medium","high"]
		var cur = order.find(str(GameState.settings.get("quality","medium")))
		var nxt = order[(cur + 1) % 3]
		GameState.settings["quality"] = nxt
		GameState.save_game()
		qb.text = "کیفیت گرافیک: " + nxt
		_apply_quality())
	v.add_child(qb)
	var back = _btn("بازگشت", 22)
	back.pressed.connect(func():
		settings_ui.visible = false
		if state == "menu":
			menu_ui.visible = true
		elif state == "pause":
			pause_ui.visible = true)
	v.add_child(back)

func _apply_quality() -> void:
	var q = str(GameState.settings.get("quality", "medium"))
	for n in get_children():
		if n is DirectionalLight3D:
			n.shadow_enabled = q != "low"

func _show_settings() -> void:
	settings_ui.visible = true

func _flash(msg: String) -> void:
	if hud_msg: hud_msg.text = msg

# ---------------- input ----------------
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if state == "game": _pause_game()
		elif state == "pause": _resume_game()
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C and state == "game": _toggle_camera()
		if event.keycode == KEY_M and state in ["garage"]: _show_menu()

# ---------------- main loop ----------------
func _process(delta: float) -> void:
	_push_engine_audio()
	# sun disc follows player
	var sd = _sun_disc()
	if sd:
		sd.position = Vector3(0, 26, -540)
	if state == "garage":
		garage_angle += delta * 0.5
		if garage_car_root:
			garage_car_root.rotation.y = garage_angle
			camera.position = Vector3(4.2, 1.8, -1.0)
			camera.look_at(Vector3(0, 0.7, -6), Vector3.UP)
		return
	if state == "menu":
		camera.position = Vector3(4.6, 1.8, 6.8)
		# aim well right of the hero car so it sits fully LEFT of the centred button
		# column, clearly visible as the menu hero (round-3 fix: it was half-hidden)
		if player_root: camera.look_at(player_root.position + Vector3(4.8, 0.7, 0), Vector3.UP)
		return
	if state != "game":
		return
	_update_game(delta)

func _update_game(delta: float) -> void:
	elapsed += delta
	var st = GameState.effective_stats(_car_def())
	var top_ms = st["top"] / 3.6
	var gas = Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W) or touch["gas"]
	var brake = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_DOWN) or touch["brake"]
	var left = Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A) or touch["left"]
	var right = Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D) or touch["right"]
	if shot_mode:
		gas = true
		if elapsed > 2.0 and elapsed < 5.0: right = true
		if elapsed >= 5.0 and elapsed < 6.5: left = true
	if countdown > 0.0:
		countdown -= delta
		gas = false
		_flash("🏁 " + fa(maxi(1, int(ceil(countdown / 0.7)))))
	if gas:
		var a = float(st["a_max"]) * (1.0 - 0.7 * clampf(speed / maxf(top_ms, 1.0), 0.0, 1.0))
		speed = minf(speed + a * delta, top_ms)
	else:
		speed = maxf(speed - 2.0 * delta, 0.0)
	if brake:
		speed = maxf(speed - float(st["brake_decel"]) * delta, 0.0)
	speed = maxf(speed - speed * 0.12 * delta, 0.0)  # drag
	# speed-sensitive steering
	var steer_target = 0.0
	if left: steer_target = -1.0
	if right: steer_target = 1.0
	steer = move_toward(steer, steer_target, delta * 4.0)
	var speed_factor = 1.0
	if speed * 3.6 > 100.0:
		speed_factor = lerpf(1.0, 0.45, clampf((speed * 3.6 - 100.0) / maxf(st["top"] - 100.0, 1.0), 0.0, 1.0))
	var steer_power = clampf(speed * 0.17, 0.0, 4.4) * float(st["handling_mult"]) * speed_factor
	lateral += steer * steer_power * delta * clampf(speed / 12.0, 0.0, 1.0)
	lateral = clampf(lateral, -ROAD_HALF - 6.0, ROAD_HALF + 6.0)
	var offroad = absf(lateral) > ROAD_HALF + 0.6
	if offroad:
		speed = maxf(speed - 14.0 * delta, 0.0)
	distance += speed * delta
	# DESIGN §4.2: 10 coins per 100m, fractional kept, floored at payout
	if mode == "endless":
		dist_cash_f = distance * 0.1
		run_cash = int(dist_cash_f) + bonus_cash
	# move world: player stays near z=0, segments & traffic move +Z
	var dz = speed * delta
	for seg in segments:
		seg.position.z += dz
		if seg.position.z > SEG_LEN:
			seg.position.z -= SEG_LEN * SEG_COUNT
	# traffic update
	var spawn_needed = traffic.size() < 12 and mode == "endless"
	for t in traffic:
		var root = t["root"] as Node3D
		root.position.z += (speed - float(t["speed"])) * delta
		root.position.x = LANES[int(t["lane"])]
		for w in t["wheels"]:
			(w["spin"] as Node3D).rotation.x -= float(t["speed"]) * delta / 0.36
		# passing / near-miss / crash
		if not bool(t["passed"]) and root.position.z > 1.5:
			t["passed"] = true
			var lat_gap = absf(root.position.x - lateral)
			# DESIGN §4.3: edge gap <=1.2m (centres < ~3.0m) AND speed > 80 km/h
			if mode == "endless" and lat_gap < 3.0 and speed * 3.6 > 80.0:
				combo += 1
				combo_timer = 3.0
				var mult = minf(1.0 + 0.5 * float(combo - 1), 5.0)
				max_combo_mult = maxf(max_combo_mult, mult)
				var gain = int(15.0 * mult)
				bonus_cash += gain
				near_count += 1
				_flash("🔥 سبقت نزدیک! +" + fa(gain) + " سکه")
		if absf(root.position.z) < 2.6 and absf(root.position.x - lateral) < 1.65 and not shot_mode:
			var rel = absf(speed - float(t["speed"])) * 3.6
			if mode == "endless" and rel > 15.0:
				_crash()
				return
			speed *= 0.7
			combo = 0
			_flash("💥 برخورد خفیف!")
		if root.position.z > 60.0 or root.position.z < -700.0:
			root.position.z = -360.0 - randf() * 40.0
			t["lane"] = randi_range(0, 2)
			t["passed"] = false
			t["speed"] = randf_range(15.0, 26.0)
	if spawn_needed and randf() < delta * 0.7:
		_spawn_traffic(360.0 + randf() * 40.0)
	if combo_timer > 0.0:
		combo_timer -= delta
		if combo_timer <= 0.0: combo = 0
	# player visuals
	player_root.position = Vector3(lateral, 0, 0)
	player_root.rotation.z = -steer * 0.045 * clampf(speed / 20.0, 0.0, 1.0)
	player_root.rotation.y = -steer * 0.06 * clampf(speed / 20.0, 0.0, 1.0)
	for w in player.get("wheels", []):
		(w["spin"] as Node3D).rotation.x -= speed * delta / 0.36
		if bool(w["front"]):
			(w["pivot"] as Node3D).rotation.y = -steer * 0.42
	# camera
	if cam_mode == 0:
		if cockpit: cockpit.visible = false
		player_root.visible = true
		var target = Vector3(lateral * 0.72, 3.1, 8.6)
		camera.position = camera.position.lerp(target, clampf(delta * 5.0, 0.0, 1.0))
		camera.look_at(Vector3(lateral * 0.9, 1.0, -14), Vector3.UP)
		camera.fov = lerpf(camera.fov, 65.0 + clampf(speed / top_ms, 0.0, 1.0) * 13.0, delta * 3.0)
	else:
		# cockpit view: player body hidden (its interior was the black mass in QA), cockpit frame instead
		if cockpit: cockpit.visible = true
		player_root.visible = false
		if steer_wheel: steer_wheel.rotation.y = -steer * 1.4
		camera.position = Vector3(lateral, 1.22, 0.35)
		camera.rotation = Vector3(deg_to_rad(-4), deg_to_rad(-steer * 3.0), 0)
		camera.fov = 75.0  # hood cam DESIGN §7.3
	# HUD
	hud_speed.text = fa(int(speed * 3.6))
	if mode == "endless":
		hud_cash.text = "💰 +" + fa(run_cash) + " سکه"
		hud_dist.text = "🛣 " + fa(int(distance)) + " متر"
		hud_combo.text = ("کمبو ×" + fa(int(minf(1.0 + 0.5 * float(maxi(combo - 1, 0)), 5.0) * 10) / 10.0)) if combo > 0 else ""
	else:
		hud_cash.text = ""
		hud_combo.text = ""
		var mm = int(elapsed) / 60; var ss = int(elapsed) % 60
		hud_dist.text = "🌅 آزاد  •  " + fa(mm) + ":" + (fa(ss) if ss >= 10 else "۰" + fa(ss)) + "  •  " + fa(int(distance)) + " متر"
	if hud_msg and hud_msg.text != "" and combo_timer <= 3.4 and not hud_msg.text.begins_with("🏁"):
		pass
	# screenshot mode
	if shot_mode:
		shot_frames += 1
		if shot_frames == 420:
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("res://test-frames/engine-first.png")
			print("SHOT_SAVED")
			get_tree().quit()
