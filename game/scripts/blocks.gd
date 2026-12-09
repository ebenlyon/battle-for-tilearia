class_name Blocks
## Block ids and their properties.

const AIR := 0
const BEDROCK := 1
const MOUNTAIN := 2
const STONE := 3
const ORE := 4
const DIRT := 5
const SAND := 6
const WATER_SHALLOW := 7
const WATER_DEEP := 8
const GRASS_FOREST := 9
const GRASS_JUNGLE := 10
const WOOD_FOREST := 11
const LEAF_FOREST := 12
const WOOD_JUNGLE := 13
const LEAF_JUNGLE := 14
const BRIDGE := 15
const BUILT_QUEEN := 16
const BUILT_BRIAR := 17
const SOIL_FOREST := 18
const COUNT := 19

const COLORS := [
	Color(0, 0, 0, 0),          # air
	Color("2a2630"),            # bedrock
	Color("6f6d72"),            # mountain
	Color("8a8790"),            # stone
	Color("a98bd6"),            # ore (amethyst-like)
	Color("8c6a4a"),            # dirt
	Color("e8d48f"),            # sand
	Color("6ff0e6"),            # shallow water
	Color("2f6ff0"),            # deep water
	Color("c4b0d8"),            # forest grass (lavender)
	Color("5fa83c"),            # jungle grass
	Color("e6dcee"),            # forest wood (pale)
	Color("b48fd6"),            # forest leaves (lavender)
	Color("5a3d24"),            # jungle wood
	Color("2f7a2a"),            # jungle leaves
	Color("8fb86a"),            # land bridge
	Color("d7c3ef"),            # Lavender Queen built block
	Color("c8552e"),            # Briared Flowers built block
	Color("9c8fa8"),            # forest soil
]

const NAMES := ["Air", "Bedrock", "Mountain", "Stone", "Ore", "Dirt", "Sand",
	"Shallow water", "Deep water", "Forest grass", "Jungle grass", "Forest wood",
	"Forest leaves", "Jungle wood", "Jungle leaves", "Land bridge", "Queen wall",
	"Briar wall", "Forest soil"]

## Resources gained by digging this block.
const YIELD := [0, 0, 0, 1, 6, 1, 1, 0, 0, 1, 1, 3, 1, 3, 1, 0, 1, 1, 1]


static func is_water(id: int) -> bool:
	return id == WATER_SHALLOW or id == WATER_DEEP


static func is_solid(id: int) -> bool:
	return id != AIR and not is_water(id)


static func is_tree(id: int) -> bool:
	return id == WOOD_FOREST or id == WOOD_JUNGLE or id == LEAF_FOREST or id == LEAF_JUNGLE


static func is_leaf(id: int) -> bool:
	return id == LEAF_FOREST or id == LEAF_JUNGLE


static func is_trunk(id: int) -> bool:
	return id == WOOD_FOREST or id == WOOD_JUNGLE


static func indestructible(id: int, bridge_destructible: bool) -> bool:
	if id == BRIDGE:
		return not bridge_destructible
	return id == AIR or id == BEDROCK or id == MOUNTAIN or is_water(id)
