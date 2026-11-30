class_name Smelting
extends RefCounted
## Furnace recipes like the classic game: what an item becomes after
## COOK_TICKS in a burning furnace. Fuel times are in Items.fuel_ticks().

const COOK_TICKS := 200

const RECIPES := {
	"cobblestone": "stone", "sand": "glass",
	"oak_log": "charcoal", "birch_log": "charcoal", "spruce_log": "charcoal",
	"iron_ore": "iron_ingot", "gold_ore": "gold_ingot", "diamond_ore": "diamond",
	"raw_iron": "iron_ingot", "raw_gold": "gold_ingot",
	"coal_ore": "coal", "redstone_ore": "redstone", "lapis_ore": "lapis_lazuli",
	"clay_ball": "brick", "cactus": "cactus_green", "wet_sponge": "sponge",
	"plain_stone_slab": "stone_slab", # (the slab of smooth stone: Beta's)
	"porkchop": "cooked_porkchop", "raw_fish": "cooked_fish", "raw_beef": "cooked_beef", "raw_chicken": "cooked_chicken",
}


## What `id` smelts into, or AIR.
static func result_of(id: int) -> int:
	if id == Blocks.AIR:
		return Blocks.AIR
	if Items.is_block(id):
		id = Blocks.item_of(id) # lying logs: the log
	var result: String = RECIPES.get(Items.name_of(id), "")
	return Items.id_of(result) if result != "" else Blocks.AIR
