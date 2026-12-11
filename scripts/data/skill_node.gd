class_name SkillNode
extends Resource
## One node in a unit's skill tree: a stat boost, or an ability (defined in
## data/abilities.json, run in battle by scripts/battle/abilities.gd). Modelled on Frontline Tactics' commander trees: each tier of a
## branch offers a pair of nodes and you may take only one of the pair.

@export var id: StringName
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var branch: int = 0
@export var tier: int = 0
@export var cost: int = 1                     ## skill points
@export var required_level: int = 1
@export var requires: Array[StringName] = []  ## needs ANY one of these (previous tier)
@export var exclusive_group: StringName       ## nodes sharing a group are mutually exclusive
@export var stat_bonus: Dictionary = {}       ## stat -> flat bonus, e.g. {"str": 2}
@export var ability: StringName               ## ability id from data/abilities.json (empty = none)
