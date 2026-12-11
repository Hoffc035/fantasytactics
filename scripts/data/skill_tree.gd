class_name SkillTree
extends Resource
## Per-class skill tree. Units spend skill points earned on level-up to unlock nodes.
## Stat bonuses are applied by UnitRecord.effective_stats(); abilities are handed to the
## BattleUnit (see BattleUnit.refresh_abilities and scripts/battle/abilities.gd).

@export var id: StringName
@export var display_name: String = ""
@export var branch_names: Array[String] = []
@export var nodes: Array[SkillNode] = []


func find(node_id: StringName) -> SkillNode:
	for n in nodes:
		if n.id == node_id:
			return n
	return null


## Why a node can't be unlocked, or "" if it can.
func unlock_block_reason(record: UnitRecord, node_id: StringName) -> String:
	var n := find(node_id)
	if n == null:
		return "Unknown skill"
	if record.unlocked.has(String(node_id)):
		return "Already learned"
	if record.level < n.required_level:
		return "Needs level %d" % n.required_level
	if record.skill_points < n.cost:
		return "Needs %d skill point(s)" % n.cost
	if not n.requires.is_empty():
		var ok := false
		for r in n.requires:
			if record.unlocked.has(String(r)):
				ok = true
				break
		if not ok:
			return "Learn a skill from the tier below first"
	if n.exclusive_group != &"":
		for other in nodes:
			if other != n and other.exclusive_group == n.exclusive_group and record.unlocked.has(String(other.id)):
				return "Already chose %s" % other.display_name
	return ""


func can_unlock(record: UnitRecord, node_id: StringName) -> bool:
	return unlock_block_reason(record, node_id) == ""


func unlock(record: UnitRecord, node_id: StringName) -> bool:
	if not can_unlock(record, node_id):
		return false
	var n := find(node_id)
	record.skill_points -= n.cost
	record.unlocked.append(String(node_id))
	return true


func stat_bonuses(unlocked: Array) -> Dictionary:
	var out := {}
	for id in unlocked:
		var n := find(StringName(id))
		if n == null:
			continue
		for k in n.stat_bonus:
			out[k] = int(out.get(k, 0)) + int(n.stat_bonus[k])
	return out


func abilities(unlocked: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in unlocked:
		var n := find(StringName(id))
		if n != null and n.ability != &"":
			out.append(n.ability)
	return out
