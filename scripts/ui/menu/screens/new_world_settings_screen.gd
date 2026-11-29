class_name NewWorldSettingsScreen
extends OptionsScreen
## "World Settings" of Create New World, looking like the Options (a
## sidebar of pages, rows with a line and a reset arrow): World Settings
## (the world's type, the bonus chest, the biome to start in), Game Rules
## (every rule of GameRules, as the world starts) and Mob Spawning (which
## creatures spawn by themselves). It edits the `draft` CreateWorldScreen
## makes the world from: {"type": index of CreateWorldScreen.TYPES,
## "bonus_chest", "start_biome" ("" = any), "biome" (the one last picked),
## "rules": {name: value, only the changed ones}, "no_spawn": [creatures]}.

var draft := {}


static func new_draft() -> Dictionary:
	return {"type": 0, "bonus_chest": false, "start_biome": "", "biome": "", "rules": {}, "no_spawn": []}


func _init(world_draft: Dictionary) -> void:
	title = "World Settings"
	draft = world_draft
	_category = "world"
	_remember_category = false


func _categories() -> Array:
	return [["world", "World Settings", "wooden_shovel"], ["rules", "Game Rules", "paper"], ["mobs", "Mob Spawning", "egg"]]


## The biomes a world of the chosen type can start in (none for the types
## without biomes of their own).
func _start_biomes() -> PackedStringArray:
	var type: Array = CreateWorldScreen.TYPES[int(draft.type)]
	if type[1] != VoxelWorld.Generator.BETA:
		return PackedStringArray()
	return PackedStringArray(BetaGenerator.BIOME_NAMES)


static func biome_label(biome: String) -> String:
	return biome.capitalize()


func _entries(id: String) -> Array:
	var result := []
	match id:
		"world":
			var types := PackedStringArray()
			for type: Array in CreateWorldScreen.TYPES:
				types.append(type[0])
			result.append(_setting_entry(Setting.choice("type", "World Type", types, 0).bind(
				func() -> Variant: return int(draft.type),
				func(value: Variant) -> void:
					draft.type = int(value)
					if _start_biomes().is_empty():
						draft.start_biome = ""
					show_category.call_deferred("world"))))
			var debug: bool = CreateWorldScreen.TYPES[int(draft.type)][1] == VoxelWorld.Generator.DEBUG
			if not debug:
				result.append(_setting_entry(Setting.toggle("bonus_chest", "Bonus Chest", false).bind(
					func() -> Variant: return bool(draft.bonus_chest),
					func(value: Variant) -> void: draft.bonus_chest = bool(value))))
			var biomes := _start_biomes()
			if not biomes.is_empty():
				result.append({"group": "Overworld"})
				result.append(_setting_entry(Setting.toggle("start_biome", "Starting Biome", false).bind(
					func() -> Variant: return str(draft.start_biome) != "",
					func(value: Variant) -> void:
						var picked := str(draft.biome) if str(draft.biome) in biomes else biomes[biomes.size() - 1]
						draft.start_biome = picked if bool(value) else ""
						show_category.call_deferred("world"))))
				if str(draft.start_biome) != "":
					result.append({"build": func() -> Control:
						var button := Button.new()
						button.focus_mode = Control.FOCUS_NONE
						button.clip_text = true
						button.text = biome_label(str(draft.start_biome))
						button.pressed.connect(func() -> void:
							menu.push(BiomePickerScreen.new(biomes, str(draft.start_biome), func(biome: String) -> void:
								draft.start_biome = biome
								draft.biome = biome
								show_category("world"))))
						return _row("", button)})
		"rules":
			var rules: Dictionary = draft.rules
			for rule_name in GameRules.names():
				var rule: Dictionary = GameRules.rules[rule_name]
				var fallback: Variant = GameRules.default_of(rule_name)
				var label: String = GameRules.LABELS.get(rule_name, rule_name)
				var setting: Setting
				if rule.type is BoolArgument:
					setting = Setting.toggle(rule_name, label, bool(fallback))
				else:
					var type: IntegerArgument = rule.type
					setting = Setting.range_of(rule_name, label, type.min_value, mini(type.max_value, 12), int(fallback))
				var whole := not rule.type is BoolArgument
				result.append(_setting_entry(setting.bind(
					func() -> Variant: return rules.get(rule_name, fallback),
					func(value: Variant) -> void:
						var now: Variant = int(value) if whole else bool(value)
						if now == fallback:
							rules.erase(rule_name)
						else:
							rules[rule_name] = now)))
		"mobs":
			var off: Array = draft.no_spawn
			for group: Array in [["Monsters", MobSpawner.MONSTERS.keys()], ["Animals", MobSpawner.ANIMALS.keys() + ["wolf", "squid"]]]:
				result.append({"group": group[0]})
				for mob: String in group[1]:
					result.append(_setting_entry(Setting.toggle("spawn_" + mob, mob.capitalize(), true).bind(
						func() -> Variant: return not off.has(mob),
						func(value: Variant) -> void:
							off.erase(mob)
							if not bool(value):
								off.append(mob))))
	return result
