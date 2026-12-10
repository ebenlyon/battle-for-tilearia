class_name Terrain
extends Node3D
## Draws the block world as chunk meshes and owns the fog-of-war texture.

const CS := 16  # chunk size in x and z (chunks are full height)

var world: VoxelWorld
var solid_mat: ShaderMaterial
var water_mat: ShaderMaterial
var fog_image: Image
var fog_tex: ImageTexture
var chunks := {}  # Vector2i -> [MeshInstance3D solid, MeshInstance3D water]
var dirty := {}

const FACES := [
	# normal, 4 corners (unit cube), shade
	[Vector3i(1, 0, 0), [Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(1, 0, 1)], 0.80],
	[Vector3i(-1, 0, 0), [Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0), Vector3(0, 0, 0)], 0.80],
	[Vector3i(0, 1, 0), [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0)], 1.00],
	[Vector3i(0, -1, 0), [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)], 0.55],
	[Vector3i(0, 0, 1), [Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1), Vector3(0, 0, 1)], 0.70],
	[Vector3i(0, 0, -1), [Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 0, 0)], 0.70],
]


func setup(w: VoxelWorld) -> void:
	world = w
	fog_image = Image.create(VoxelWorld.SX, VoxelWorld.SZ, false, Image.FORMAT_RG8)
	fog_image.fill(Color(0, 0, 0))
	fog_tex = ImageTexture.create_from_image(fog_image)

	solid_mat = ShaderMaterial.new()
	solid_mat.shader = load("res://shaders/terrain.gdshader")
	solid_mat.set_shader_parameter("fog_tex", fog_tex)
	solid_mat.set_shader_parameter("map_size", Vector2(VoxelWorld.SX, VoxelWorld.SZ))
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://shaders/water.gdshader")
	water_mat.set_shader_parameter("fog_tex", fog_tex)
	water_mat.set_shader_parameter("map_size", Vector2(VoxelWorld.SX, VoxelWorld.SZ))

	for cz in ceili(float(VoxelWorld.SZ) / CS):
		for cx in ceili(float(VoxelWorld.SX) / CS):
			var a := MeshInstance3D.new()
			var b := MeshInstance3D.new()
			a.material_override = solid_mat
			b.material_override = water_mat
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(a)
			add_child(b)
			chunks[Vector2i(cx, cz)] = [a, b]
			_build_chunk(Vector2i(cx, cz))


func mark_dirty(x: int, z: int) -> void:
	var c := Vector2i(x / CS, z / CS)
	dirty[c] = true
	if x % CS == 0 and x > 0:
		dirty[Vector2i(c.x - 1, c.y)] = true
	if x % CS == CS - 1:
		dirty[Vector2i(c.x + 1, c.y)] = true
	if z % CS == 0 and z > 0:
		dirty[Vector2i(c.x, c.y - 1)] = true
	if z % CS == CS - 1:
		dirty[Vector2i(c.x, c.y + 1)] = true


func _process(_delta: float) -> void:
	if dirty.is_empty():
		return
	for c in dirty.keys():
		if chunks.has(c):
			_build_chunk(c)
	dirty.clear()


func _transparent(id: int) -> bool:
	return id == Blocks.AIR or Blocks.is_water(id)


func _build_chunk(c: Vector2i) -> void:
	var sv := PackedVector3Array()
	var sn := PackedVector3Array()
	var sc := PackedColorArray()
	var wv := PackedVector3Array()
	var wn := PackedVector3Array()
	var wc := PackedColorArray()
	var x0 := c.x * CS
	var z0 := c.y * CS
	var x1 := mini(x0 + CS, VoxelWorld.SX)
	var z1 := mini(z0 + CS, VoxelWorld.SZ)
	var d := world.data
	for z in range(z0, z1):
		for x in range(x0, x1):
			for y in VoxelWorld.SY:
				var id: int = d[(y * VoxelWorld.SZ + z) * VoxelWorld.SX + x]
				if id == Blocks.AIR:
					continue
				var water := Blocks.is_water(id)
				var base: Color = Blocks.COLORS[id]
				var jitter := 0.93 + 0.07 * VoxelWorld._hash(x, z, y)
				for f in FACES:
					var n: Vector3i = f[0]
					var nb := world.get_block(x + n.x, y + n.y, z + n.z)
					if water:
						if nb != Blocks.AIR:
							continue
					elif not _transparent(nb):
						continue
					var col: Color = base * (float(f[2]) * jitter)
					col.a = 1.0
					var corners: Array = f[1]
					var p := Vector3(x, y, z)
					var verts := wv if water else sv
					var norms := wn if water else sn
					var cols := wc if water else sc
					var top_drop := 0.15 if (water and n.y == 1) else 0.0
					var c0: Vector3 = p + corners[0]
					var c1: Vector3 = p + corners[1]
					var c2: Vector3 = p + corners[2]
					var c3: Vector3 = p + corners[3]
					if top_drop > 0.0:
						c0.y -= top_drop
						c1.y -= top_drop
						c2.y -= top_drop
						c3.y -= top_drop
					verts.append_array([c0, c2, c1, c0, c3, c2])  # clockwise, so Godot treats it as the front face
					var nv := Vector3(n)
					norms.append_array([nv, nv, nv, nv, nv, nv])
					cols.append_array([col, col, col, col, col, col])
	var pair: Array = chunks[c]
	pair[0].mesh = _make_mesh(sv, sn, sc)
	pair[1].mesh = _make_mesh(wv, wn, wc)


func _make_mesh(v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray) -> ArrayMesh:
	if v.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## vis: PackedByteArray of SX*SZ (1 = currently visible). Explored memory is kept in G.
func update_fog(vis: PackedByteArray) -> void:
	var data := fog_image.get_data()
	for i in vis.size():
		var v := vis[i]
		data[i * 2] = 255 if v else 0
		if v:
			data[i * 2 + 1] = 255
	fog_image.set_data(VoxelWorld.SX, VoxelWorld.SZ, false, Image.FORMAT_RG8, data)
	fog_tex.update(fog_image)


func set_darkness(night_amount: float, rain_amount: float) -> void:
	solid_mat.set_shader_parameter("night", night_amount)
	water_mat.set_shader_parameter("night", night_amount)
	solid_mat.set_shader_parameter("rain", rain_amount)
	water_mat.set_shader_parameter("rain", rain_amount)
