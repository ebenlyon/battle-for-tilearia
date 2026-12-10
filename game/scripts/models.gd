class_name Models
## Simple placeholder models built from primitive shapes, in each creature's palette.

static var _mats := {}


static func mat(c: Color, emission := 0.0) -> StandardMaterial3D:
	var key := c.to_html() + str(emission)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	_mats[key] = m
	return m


static func part(parent: Node3D, mesh: Mesh, c: Color, pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE, emission := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(c, emission)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	parent.add_child(mi)
	return mi


static func sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


static func cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = 6
	c.rings = 1
	return c


static func prism(size: Vector3) -> PrismMesh:
	var p := PrismMesh.new()
	p.size = size
	return p


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


# ---------------------------------------------------------------- Lavender Queen faction

const LAV_LIGHT := Color("efe4f7")
const LAV := Color("cdb3e6")
const LAV_DARK := Color("9a7cb8")
const PEARL := Color("fbf3ff")
const EGG := Color("f4c6e6")


## The base Lavender unit: a leafy, long-necked insectoid on four stilt legs.
static func lavender_drone(root: Node3D, s := 1.0) -> void:
	var b := Node3D.new()
	b.scale = Vector3.ONE * s
	root.add_child(b)
	# body made of layered petals
	part(b, sphere(0.42), LAV, Vector3(0, 1.05, 0), Vector3.ZERO, Vector3(1.0, 0.8, 1.6))
	for i in 5:
		part(b, prism(Vector3(0.35, 0.9, 0.06)), LAV_LIGHT, Vector3(0, 1.15, -0.3 - i * 0.18),
			Vector3(-70 - i * 4, 0, (i % 2) * 14 - 7), Vector3(1, 1, 1))
	# neck and head
	part(b, cyl(0.12, 0.2, 0.8), LAV_LIGHT, Vector3(0, 1.5, 0.55), Vector3(35, 0, 0))
	var head := Node3D.new()
	head.position = Vector3(0, 1.85, 0.85)
	b.add_child(head)
	part(head, prism(Vector3(0.22, 0.6, 0.22)), LAV_LIGHT, Vector3(0, 0, 0.18), Vector3(90, 0, 0))
	part(head, sphere(0.05), Color("dfe8ff"), Vector3(0.1, 0.05, 0.08), Vector3.ZERO, Vector3.ONE, 1.5)
	part(head, sphere(0.05), Color("dfe8ff"), Vector3(-0.1, 0.05, 0.08), Vector3.ZERO, Vector3.ONE, 1.5)
	# curled horns
	for sx in [-1.0, 1.0]:
		part(head, cyl(0.02, 0.06, 0.7), LAV_DARK, Vector3(0.1 * sx, 0.35, -0.12), Vector3(-25, 0, 10 * sx))
		part(head, sphere(0.06), PEARL, Vector3(0.16 * sx, 0.68, -0.3))
	# whisker tendrils with pearls
	for i in 4:
		var a := -50.0 + i * 33.0
		var t := part(b, cyl(0.012, 0.012, 0.6), LAV_DARK, Vector3(0, 1.4, 0.7), Vector3(60, a, 0))
		part(t, sphere(0.05), PEARL, Vector3(0, 0.32, 0))
	# legs
	for lx in [-0.28, 0.28]:
		for lz in [-0.45, 0.45]:
			part(b, cyl(0.03, 0.06, 1.05), LAV_DARK, Vector3(lx, 0.5, lz), Vector3(lz * 18, 0, lx * 25))
	# feathered tail
	for i in 3:
		part(b, prism(Vector3(0.3, 1.4, 0.05)), LAV, Vector3(0.12 * (i - 1), 1.1, -1.0),
			Vector3(-75, (i - 1) * 12, 0))


## The Lavender Queen leader: a towering drone with bulbous floral egg sacs.
static func lavender_queen(root: Node3D) -> void:
	lavender_drone(root, 3.2)
	var b := Node3D.new()
	root.add_child(b)
	var spots := [Vector3(0, 2.6, 1.3), Vector3(0.6, 2.4, 0.9), Vector3(-0.6, 2.4, 0.9),
		Vector3(0, 2.3, -0.6), Vector3(0.75, 2.8, -1.1), Vector3(-0.75, 2.8, -1.1),
		Vector3(0, 3.2, -1.5), Vector3(0.5, 2.1, -1.8), Vector3(-0.5, 2.1, -1.8)]
	for p in spots:
		var r := 0.42 + 0.12 * absf(sin(p.x * 3.0 + p.z))
		part(b, sphere(r), EGG, p, Vector3.ZERO, Vector3.ONE, 0.25)
		# petals hugging each egg
		for k in 3:
			part(b, prism(Vector3(0.3, 0.55, 0.05)), LAV, p + Vector3(0, -r * 0.6, 0),
				Vector3(-30, k * 120, 0))
	# crown of tendrils
	for i in 6:
		var t := part(b, cyl(0.03, 0.06, 1.8), LAV_DARK, Vector3(0, 6.5, 2.6), Vector3(-20, i * 60, 25))
		part(t, sphere(0.12), PEARL, Vector3(0, 0.9, 0), Vector3.ZERO, Vector3.ONE, 0.6)


# ---------------------------------------------------------------- Briared Flowers faction

const PETAL := Color("e8622c")
const PETAL_DARK := Color("8e2d2a")
const STEM := Color("5f8a45")
const STEM_DARK := Color("3f6233")
const CORE := Color("3b1f14")
const BUD := Color("c8e6a0")


static func _flower_head(parent: Node3D, pos: Vector3, radius: float, petals: int, eyes: bool) -> Node3D:
	var head := Node3D.new()
	head.position = pos
	parent.add_child(head)
	for i in petals:
		var a := 360.0 / petals * i
		var holder := Node3D.new()
		holder.rotation_degrees = Vector3(0, 0, a)
		head.add_child(holder)
		var c := PETAL if i % 2 == 0 else PETAL_DARK
		part(holder, prism(Vector3(radius * 0.55, radius * 1.3, 0.06)), c, Vector3(0, radius * 0.85, 0))
	part(head, sphere(radius * 0.42), CORE, Vector3(0, 0, 0.05))
	if eyes:
		part(head, sphere(radius * 0.1), BUD, Vector3(radius * 0.15, radius * 0.08, radius * 0.38), Vector3.ZERO, Vector3.ONE, 1.2)
		part(head, sphere(radius * 0.1), BUD, Vector3(-radius * 0.15, radius * 0.08, radius * 0.38), Vector3.ZERO, Vector3.ONE, 1.2)
	return head


## The base Briared Flower unit: a flower head on a knot of tendril legs.
static func briarling(root: Node3D) -> void:
	var b := Node3D.new()
	root.add_child(b)
	for i in 5:
		var a := i * 72.0
		part(b, cyl(0.04, 0.08, 1.0), STEM if i % 2 else STEM_DARK,
			Vector3(sin(deg_to_rad(a)) * 0.22, 0.45, cos(deg_to_rad(a)) * 0.22),
			Vector3(cos(deg_to_rad(a)) * 22, 0, -sin(deg_to_rad(a)) * 22))
	part(b, cyl(0.08, 0.12, 0.6), STEM, Vector3(0, 1.1, 0))
	# leaf arms
	part(b, prism(Vector3(0.25, 0.7, 0.05)), STEM, Vector3(0.35, 1.05, 0), Vector3(0, 0, -70))
	part(b, prism(Vector3(0.25, 0.7, 0.05)), STEM, Vector3(-0.35, 1.05, 0), Vector3(0, 0, 70))
	var head := _flower_head(b, Vector3(0, 1.55, 0.05), 0.42, 8, true)
	head.rotation_degrees = Vector3(-10, 0, 0)
	for sx in [-1.0, 1.0]:
		var t := part(head, cyl(0.012, 0.012, 0.5), STEM_DARK, Vector3(0.3 * sx, 0.3, -0.05), Vector3(0, 0, -30 * sx))
		part(t, sphere(0.05), BUD, Vector3(0, 0.26, 0))


## The giant Briar Flower leader: a huge bloom on a braid of tendrils.
static func briar_mother(root: Node3D) -> void:
	var b := Node3D.new()
	root.add_child(b)
	for i in 7:
		var a := i * 360.0 / 7.0
		var r := deg_to_rad(a)
		part(b, cyl(0.15, 0.35, 3.2), STEM if i % 2 else STEM_DARK,
			Vector3(sin(r) * 1.1, 1.4, cos(r) * 1.1), Vector3(cos(r) * 25, 0, -sin(r) * 25))
	for i in 4:
		part(b, cyl(0.3, 0.45, 3.0), STEM if i % 2 else STEM_DARK,
			Vector3(sin(i * 1.6) * 0.25, 4.2, cos(i * 1.6) * 0.25), Vector3(6 * sin(i * 2.0), i * 40, 6 * cos(i * 2.0)))
	for sx in [-1.0, 1.0]:
		part(b, prism(Vector3(0.7, 2.6, 0.08)), STEM, Vector3(1.4 * sx, 4.5, 0), Vector3(0, 0, -60 * sx))
	var head := _flower_head(b, Vector3(0, 7.2, 0.3), 2.3, 14, false)
	head.rotation_degrees = Vector3(-15, 0, 0)
	_flower_head(head, Vector3(0, 0, 0.1), 1.3, 10, false)
	for i in 10:
		var a := deg_to_rad(i * 36.0)
		part(head, sphere(0.12), BUD, Vector3(sin(a) * 1.2, cos(a) * 1.2, 0.35), Vector3.ZERO, Vector3.ONE, 0.8)
	for i in 4:
		var t := part(head, cyl(0.03, 0.03, 2.2), STEM_DARK, Vector3(0, 0, -0.1), Vector3(0, 0, -60 + i * 40))
		part(t, sphere(0.2), BUD, Vector3(0, 1.1, 0), Vector3.ZERO, Vector3.ONE, 0.6)


## A Briar seed pod: a bulb that units can be born from once grown.
static func seed_pod(root: Node3D) -> void:
	var b := Node3D.new()
	root.add_child(b)
	part(b, sphere(0.6), STEM, Vector3(0, 0.6, 0), Vector3.ZERO, Vector3(1, 1.3, 1))
	for i in 5:
		var holder := Node3D.new()
		holder.rotation_degrees = Vector3(0, i * 72, 0)
		b.add_child(holder)
		part(holder, prism(Vector3(0.35, 0.8, 0.05)), PETAL, Vector3(0, 0.55, 0.45), Vector3(-25, 0, 0))
	part(b, sphere(0.15), BUD, Vector3(0, 1.4, 0), Vector3.ZERO, Vector3.ONE, 0.8)


# ---------------------------------------------------------------- rulebook pieces

## Worker Larvae: a small larvae with a pale digging claw.
static func worker_larvae(root: Node3D) -> void:
	lavender_drone(root, 0.55)
	part(root, prism(Vector3(0.12, 0.45, 0.12)), PEARL, Vector3(0.18, 0.75, 0.55), Vector3(70, 0, 0))
	part(root, sphere(0.12), Color("a8865c"), Vector3(-0.2, 0.75, -0.2))


## A silk cocoon wrapping an ensnared unit.
static func cocoon(root: Node3D) -> void:
	part(root, sphere(0.42), Color("f3eef7"), Vector3(0, 0.55, 0), Vector3.ZERO, Vector3(1, 1.4, 1), 0.15)
	for i in 4:
		part(root, cyl(0.44, 0.44, 0.05), LAV_LIGHT, Vector3(0, 0.25 + i * 0.2, 0), Vector3(8 * (i - 1.5), 0, 6))


static func egg(root: Node3D) -> void:
	part(root, sphere(0.32), EGG, Vector3(0, 0.38, 0), Vector3.ZERO, Vector3(1, 1.25, 1), 0.3)
	for k in 3:
		part(root, prism(Vector3(0.22, 0.4, 0.04)), LAV, Vector3(0, 0.12, 0), Vector3(-30, k * 120, 0))


## The Chrysalis: a hanging floral pod on a stalk where Eggs are laid.
static func chrysalis(root: Node3D) -> void:
	part(root, cyl(0.9, 1.2, 0.4), LAV_DARK, Vector3(0, 0.2, 0))
	part(root, sphere(0.95), LAV, Vector3(0, 1.6, 0), Vector3.ZERO, Vector3(1, 1.5, 1), 0.1)
	for i in 6:
		var h := Node3D.new()
		h.rotation_degrees = Vector3(0, i * 60, 0)
		root.add_child(h)
		part(h, prism(Vector3(0.6, 1.9, 0.06)), LAV_LIGHT, Vector3(0, 1.5, 0.85), Vector3(-12, 0, 0))
	part(root, sphere(0.25), PEARL, Vector3(0, 3.1, 0), Vector3.ZERO, Vector3.ONE, 0.8)


## Root Sapling: a stubby root-bulb that tunnels under creep.
static func root_sapling(root: Node3D) -> void:
	part(root, sphere(0.35), Color("7a5534"), Vector3(0, 0.4, 0), Vector3.ZERO, Vector3(1, 0.8, 1.2))
	for i in 4:
		var a := i * 90.0
		part(root, cyl(0.02, 0.06, 0.6), STEM_DARK, Vector3(sin(deg_to_rad(a)) * 0.25, 0.2, cos(deg_to_rad(a)) * 0.25),
			Vector3(cos(deg_to_rad(a)) * 40, 0, -sin(deg_to_rad(a)) * 40))
	part(root, prism(Vector3(0.18, 0.5, 0.05)), STEM, Vector3(0, 0.85, 0))
	part(root, sphere(0.08), BUD, Vector3(0, 1.1, 0), Vector3.ZERO, Vector3.ONE, 0.8)


## Prickly Thicket: a mound of thorny stems where Saplings grow.
static func thicket(root: Node3D) -> void:
	part(root, sphere(1.1), STEM_DARK, Vector3(0, 0.3, 0), Vector3.ZERO, Vector3(1.2, 0.6, 1.2))
	for i in 9:
		var a := deg_to_rad(i * 40.0)
		var r := 0.4 + 0.5 * float(i % 3) / 2.0
		part(root, prism(Vector3(0.18, 1.4 + 0.3 * (i % 2), 0.18)), STEM if i % 2 else PETAL_DARK,
			Vector3(sin(a) * r, 1.0, cos(a) * r), Vector3(cos(a) * 18, 0, -sin(a) * 18))
	part(root, sphere(0.3), PETAL, Vector3(0, 1.9, 0), Vector3.ZERO, Vector3.ONE, 0.5)
