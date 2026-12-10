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
const RUIN := 19
const CREEP := 20
const COUNT := 21

## Resource types.
const RES_NONE := -1
const RES_WOOD := 0
const RES_STONE := 1
const RES_GOLD := 2
const RES_RUIN := 3
const RES_NAMES := ["Wood", "Stone", "Gold"]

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
	Color("b9a46a"),            # ruin stone
	Color("2f6b3a"),            # jungle creep
]

const NAMES := ["Air", "Bedrock", "Mountain", "Stone", "Ore", "Dirt", "Sand",
	"Shallow water", "Deep water", "Forest grass", "Jungle grass", "Forest wood",
	"Forest leaves", "Jungle wood", "Jungle leaves", "Land bridge", "Queen wall",
	"Briar wall", "Forest soil", "Ruin stone", "Jungle creep"]



## Which resource a mined block gives.
static func resource_of(id: int) -> int:
	match id:
		WOOD_FOREST, WOOD_JUNGLE:
			return RES_WOOD
		STONE:
			return RES_STONE
		ORE:
			return RES_GOLD
		RUIN:
			return RES_RUIN
	return RES_NONE


static func mine_seconds(id: int) -> float:
	match resource_of(id):
		RES_WOOD:
			return Config.f("mine_seconds_wood", 2.0)
		RES_STONE:
			return Config.f("mine_seconds_stone", 3.0)
		RES_GOLD:
			return Config.f("mine_seconds_gold", 3.0)
		RES_RUIN:
			return Config.f("mine_seconds_ruin", 3.0)
	return Config.f("mine_seconds_soft", 0.5)


static func is_forest_ground(id: int) -> bool:
	return id == GRASS_FOREST or id == SOIL_FOREST or id == WOOD_FOREST or id == LEAF_FOREST or id == BUILT_QUEEN


static func is_jungle_ground(id: int) -> bool:
	return id == GRASS_JUNGLE or id == CREEP or id == WOOD_JUNGLE or id == LEAF_JUNGLE or id == BUILT_BRIAR


## Surface blocks that jungle creep paints over.
static func creepable(id: int) -> bool:
	return id == GRASS_FOREST or id == GRASS_JUNGLE or id == DIRT or id == SAND or id == SOIL_FOREST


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
