class_name BattleUnit
extends RefCounted
## A unit on the battlefield. Player units point at their persistent UnitRecord, so
## XP and level-ups during the battle land straight on the record.

var id: int = 0
var team: int = 0                ## 0 = players, 1 = enemy. Teams decide who is hostile.
var owner: int = 0               ## player slot that controls it (for co-op later)
var cls: UnitClassDef
var display_name: String = ""
var level: int = 1
var stats: Dictionary = {}       ## combat stats; stats["hp"] is max HP
var hp: int = 1
var pos: Vector2i = Vector2i.ZERO
var turn_start_pos: Vector2i = Vector2i.ZERO  ## for undoing a move
var moved: bool = false
var done: bool = false
var ai_mode: String = "aggressive"  ## enemy behaviour: aggressive | guard | hold
var record: UnitRecord = null       ## null for enemies
var move_bonus: int = 0


func stat(key: String) -> int:
	return int(stats.get(key, 0))


func max_hp() -> int:
	return stat("hp")


func move() -> int:
	return cls.move + move_bonus


func move_type() -> StringName:
	return cls.move_type


func range_min() -> int:
	return cls.range_min


func range_max() -> int:
	return cls.range_max


func has_trait(t: String) -> bool:
	return cls.traits.has(t)


func weapon() -> Dictionary:
	return cls.weapon_data()


func is_alive() -> bool:
	return hp > 0


## Re-read stats from the record after a level-up, keeping damage taken.
func sync_from_record() -> void:
	if record == null:
		return
	var lost := max_hp() - hp
	stats = record.effective_stats()
	level = record.level
	move_bonus = record.move_bonus()
	hp = maxi(1, max_hp() - lost)
