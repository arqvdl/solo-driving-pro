class_name CarFactory
extends RefCounted
## Builds a car Node3D. ALWAYS prefers an imported detailed model (.glb/.gltf/.obj)
## from assets/. The procedural fallback is a DETAILED multi-part car
## (body, hood slope, cabin, glass, 4 wheels+hubs, lights, bumpers, mirrors,
## spoiler, exhaust) — never a single box.

static func mat(color: Color, rough := 0.6, metal := 0.0, emission := Color(0,0,0), e := 0.0, alpha := -1.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	var c = color
	if alpha >= 0.0:
		c.a = alpha
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if e > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = e
	return m

static var _glow_tex: GradientTexture2D = null

# shared radial white->transparent gradient for light pools / glow quads
static func glow_texture() -> GradientTexture2D:
	if _glow_tex: return _glow_tex
	var grad = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.12), Color(1, 1, 1, 0)])
	var gt = GradientTexture2D.new()
	gt.gradient = grad; gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 128; gt.height = 128
	_glow_tex = gt
	return gt

# additive gradient quad: ground pool (flat) or glow card (upright, facing +Z or -Z)
static func _glow_quad(parent: Node, size: Vector2, pos: Vector3, tint: Color, flat := false, face_back := false) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var qm = QuadMesh.new(); qm.size = size
	mi.mesh = qm
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = glow_texture()
	m.albedo_color = tint
	m.disable_fog = true
	mi.material_override = m
	mi.position = pos
	if flat:
		mi.rotation_degrees.x = -90.0
	elif face_back:
		mi.rotation_degrees.y = 180.0
	parent.add_child(mi)
	return mi

static func _box(parent: Node, size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	if material: mi.material_override = material
	parent.add_child(mi)
	return mi

static func _cyl(parent: Node, rt: float, rb: float, h: float, pos: Vector3, material: Material, rot := Vector3.ZERO, segs := 20) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = rt; cm.bottom_radius = rb; cm.height = h; cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	if material: mi.material_override = material
	parent.add_child(mi)
	return mi

static func try_import(models: Array) -> Node3D:
	for p in models:
		if ResourceLoader.exists(p):
			var res = load(p)
			if res is PackedScene:
				var inst = res.instantiate()
				if inst:
					return inst
			elif res is ArrayMesh:
				var mi = MeshInstance3D.new()
				mi.mesh = res
				return mi
	return null

static func build(models: Array, paint: Color, sporty = false, target_len := 4.3, with_spot := false) -> Dictionary:
	var imported = try_import(models)
	if imported:
		var root = Node3D.new()
		var holder = Node3D.new()
		holder.rotation.y = PI  # Quaternius/Kenney/Khronos cars face +Z; Godot forward is -Z
		holder.add_child(imported)
		root.add_child(holder)
		var aabb = _combined_aabb(holder)
		if aabb.size.z > 0.01:
			var s = 1.0
			if target_len > 0.0:
				s = target_len / aabb.size.z
			elif aabb.size.z < 3.2:
				s = 4.3 / aabb.size.z
			elif aabb.size.z > 20.0:
				s = 8.0 / aabb.size.z
			holder.scale = Vector3.ONE * s
			aabb = _combined_aabb(holder)
			holder.position.y -= aabb.position.y
			holder.position.z -= (aabb.position.z + aabb.size.z * 0.5)
			holder.position.x -= (aabb.position.x + aabb.size.x * 0.5)
		# paint: tint largest texture-less mesh (Quaternius body) with chosen paint
		var best: MeshInstance3D = null
		var best_vol = 0.0
		var stack2: Array = [imported]
		while not stack2.is_empty():
			var cur: Node = stack2.pop_back()
			if cur is MeshInstance3D and cur.mesh:
				var v = cur.get_aabb().size.x * cur.get_aabb().size.y * cur.get_aabb().size.z
				if v > best_vol:
					best_vol = v; best = cur
			for c in cur.get_children(): stack2.push_back(c)
		var paint_parts: Array = []
		if best and best.mesh.get_surface_count() > 0:
			var m0 = best.mesh.surface_get_material(0)
			var has_tex = m0 is StandardMaterial3D and (m0 as StandardMaterial3D).albedo_texture != null
			if not has_tex and m0 != null:
				var pm = (m0 as Material).duplicate() as StandardMaterial3D
				if pm:
					pm.albedo_color = paint
					pm.metallic = 0.45; pm.roughness = 0.32
					best.set_surface_override_material(0, pm)
					paint_parts.append(best)
		# emissive lights so cars never read as dark silhouettes (root space: front = -Z, rear = +Z)
		var dims = _combined_aabb(holder)
		if dims.size.z > 0.5:
			var hw = dims.size.x * 0.31
			var ly = dims.position.y + dims.size.y * 0.60
			# player taillights burn hotter + bigger so they read on the red body (round-3)
			var tl_m = mat(Color(0.85, 0.04, 0.04), 0.3, 0.0, Color(1, 0.02, 0.02), 5.2 if with_spot else 3.2)
			var hl_m = mat(Color(1, 0.92, 0.7), 0.3, 0.0, Color(1, 0.9, 0.62), 2.6)
			var tl_w = 0.46 if with_spot else 0.36
			_box(root, Vector3(tl_w, 0.13, 0.06), Vector3(-hw, ly, dims.end.z + 0.02), tl_m)
			_box(root, Vector3(tl_w, 0.13, 0.06), Vector3(hw, ly, dims.end.z + 0.02), tl_m)
			_box(root, Vector3(0.34, 0.11, 0.06), Vector3(-hw, ly, dims.position.z - 0.02), hl_m)
			_box(root, Vector3(0.34, 0.11, 0.06), Vector3(hw, ly, dims.position.z - 0.02), hl_m)
			# light signature that GL Compatibility spotlights alone under-deliver:
			# additive gradient pools on the asphalt + glow cards at the lamps
			_glow_quad(root, Vector2(3.6, 9.0), Vector3(0, 0.09, dims.position.z - 4.6), Color(2.3, 1.6, 0.85, 1.0), true)
			_glow_quad(root, Vector2(2.8, 3.2), Vector3(0, 0.095, dims.position.z - 1.7), Color(2.6, 1.85, 1.0, 1.0), true)
			_glow_quad(root, Vector2(2.6, 3.6), Vector3(0, 0.09, dims.end.z + 1.7), Color(0.95, 0.10, 0.06, 0.7), true)
			for sx in [-hw, hw]:
				_glow_quad(root, Vector2(0.62, 0.42), Vector3(sx, ly, dims.end.z + 0.06), Color(1.0, 0.14, 0.08, 0.65))
				_glow_quad(root, Vector2(0.5, 0.34), Vector3(sx, ly, dims.position.z - 0.06), Color(1.0, 0.85, 0.55, 0.75), false, true)
			if with_spot:
				# real headlight beams: hotter, aimed down at the road, gentler falloff
				for sx in [-hw, hw]:
					var sp = SpotLight3D.new()
					sp.position = Vector3(sx, ly, dims.position.z - 0.1)
					sp.rotation_degrees = Vector3(-8, 0, 0)
					sp.light_color = Color(1, 0.78, 0.5)
					sp.light_energy = 9.0
					sp.spot_range = 26.0
					sp.spot_angle = 28.0
					sp.spot_attenuation = 0.5
					sp.shadow_enabled = false
					root.add_child(sp)
				# red spill light behind the player car so the taillight glow is real light too
				var omni = OmniLight3D.new()
				omni.position = Vector3(0, ly, dims.end.z + 0.6)
				omni.light_color = Color(1, 0.14, 0.08)
				omni.light_energy = 1.3
				omni.omni_range = 4.0
				omni.shadow_enabled = false
				root.add_child(omni)
		# wheels: nodes named *wheel* with a real offset position (Kenney-style) can spin
		var wheels: Array = []
		var stack3: Array = [imported]
		while not stack3.is_empty():
			var cur2: Node = stack3.pop_back()
			if cur2 is Node3D and cur2.name.to_lower().contains("wheel") and (cur2 as Node3D).position.length() > 0.05:
				wheels.append({"pivot": cur2, "spin": cur2, "front": (cur2 as Node3D).position.z > 0.0})
			for c2 in cur2.get_children(): stack3.push_back(c2)
		return {"root":root,"wheels":wheels,"imported":true,"paint_parts":paint_parts}
	return _build_detailed(paint, sporty)

static func _aabb_rec(n: Node, xf: Transform3D, out: Dictionary) -> void:
	var local_xf = xf
	if n is Node3D:
		local_xf = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var b = local_xf * (n as MeshInstance3D).get_aabb()
		if out["first"]:
			out["aabb"] = b; out["first"] = false
		else:
			out["aabb"] = (out["aabb"] as AABB).merge(b)
	for c in n.get_children():
		_aabb_rec(c, local_xf, out)

static func _combined_aabb(n: Node) -> AABB:
	var out = {"first": true, "aabb": AABB()}
	_aabb_rec(n, Transform3D.IDENTITY, out)
	return out["aabb"]

static func _build_detailed(paint: Color, sporty: bool) -> Dictionary:
	var root = Node3D.new()
	var body_m = mat(paint, 0.35, 0.6)
	var glass_m = mat(Color(0.08,0.12,0.2), 0.15, 0.4, Color(0,0,0), 0, 0.85)
	var black_m = mat(Color(0.05,0.05,0.06), 0.9)
	var chrome_m = mat(Color(0.8,0.82,0.85), 0.25, 0.9)
	var tire_m = mat(Color(0.03,0.03,0.03), 0.95)
	var paint_parts: Array = []
	# lower body + sculpted hood/trunk (multiple boxes, sloped via rotation)
	var lower = _box(root, Vector3(1.8,0.55,4.2), Vector3(0,0.55,0), body_m); paint_parts.append(lower)
	var hood = _box(root, Vector3(1.7,0.28,1.25), Vector3(0,0.88,-1.35), body_m, Vector3(deg_to_rad(-6),0,0)); paint_parts.append(hood)
	var trunk = _box(root, Vector3(1.7,0.3,0.9), Vector3(0,0.9,1.55), body_m, Vector3(deg_to_rad(4),0,0)); paint_parts.append(trunk)
	_box(root, Vector3(1.84,0.22,4.24), Vector3(0,0.3,0), black_m) # skirt
	# cabin + glasshouse
	var cabin = _box(root, Vector3(1.55,0.55,2.0), Vector3(0,1.12,0.15), body_m); paint_parts.append(cabin)
	_box(root, Vector3(1.6,0.42,1.7), Vector3(0,1.14,0.15), glass_m) # glass band
	_box(root, Vector3(1.5,0.1,1.9), Vector3(0,1.44,0.15), body_m) # roof
	# bumpers, grille, lights
	_box(root, Vector3(1.82,0.3,0.18), Vector3(0,0.42,-2.12), black_m)
	_box(root, Vector3(1.82,0.3,0.18), Vector3(0,0.42,2.12), black_m)
	_box(root, Vector3(1.1,0.18,0.06), Vector3(0,0.62,-2.13), chrome_m)
	var hl = mat(Color(1,0.95,0.75), 0.3, 0, Color(1,0.93,0.7), 2.5)
	var tl = mat(Color(0.9,0.05,0.05), 0.3, 0, Color(1,0,0), 2.0)
	_box(root, Vector3(0.42,0.14,0.06), Vector3(-0.6,0.72,-2.13), hl)
	_box(root, Vector3(0.42,0.14,0.06), Vector3(0.6,0.72,-2.13), hl)
	_box(root, Vector3(0.5,0.12,0.06), Vector3(-0.55,0.75,2.13), tl)
	_box(root, Vector3(0.5,0.12,0.06), Vector3(0.55,0.75,2.13), tl)
	# mirrors + spoiler + exhaust
	_box(root, Vector3(0.22,0.08,0.12), Vector3(-1.0,1.05,-0.55), body_m)
	_box(root, Vector3(0.22,0.08,0.12), Vector3(1.0,1.05,-0.55), body_m)
	if sporty:
		_box(root, Vector3(1.7,0.06,0.35), Vector3(0,1.25,2.0), black_m)
		_box(root, Vector3(0.08,0.22,0.08), Vector3(-0.7,1.1,2.0), black_m)
		_box(root, Vector3(0.08,0.22,0.08), Vector3(0.7,1.1,2.0), black_m)
	_cyl(root, 0.05, 0.05, 0.25, Vector3(-0.6,0.28,2.2), chrome_m, Vector3(PI/2,0,0))
	_cyl(root, 0.05, 0.05, 0.25, Vector3(0.6,0.28,2.2), chrome_m, Vector3(PI/2,0,0))
	# wheels: tire + hub, steerable front pivots returned via wheels list of {pivot, spin}
	var wheels: Array = []
	for spec in [[-0.85,-1.35],[0.85,-1.35],[-0.85,1.35],[0.85,1.35]]:
		var pivot = Node3D.new()
		pivot.position = Vector3(spec[0], 0.36, spec[1])
		root.add_child(pivot)
		var spin = Node3D.new()
		pivot.add_child(spin)
		_cyl(spin, 0.36, 0.36, 0.26, Vector3.ZERO, tire_m, Vector3(0,0,PI/2), 24)
		_cyl(spin, 0.19, 0.19, 0.28, Vector3.ZERO, chrome_m, Vector3(0,0,PI/2), 12)
		wheels.append({"pivot":pivot,"spin":spin,"front": spec[1] < 0.0})
	return {"root":root,"wheels":wheels,"imported":false,"paint_parts":paint_parts}

static func repaint(parts: Array, paint: Color) -> void:
	for p in parts:
		if p is MeshInstance3D:
			var m = mat(paint, 0.35, 0.6)
			p.material_override = m
