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

# --- Abilities (see data/abilities.json and scripts/battle/abilities.gd) ---
var abilities: Array[StringName] = []        ## from the skill tree, plus extra_abilities
var extra_abilities: Array[StringName] = []  ## granted by the map file ("abilities": [...])
var uses: Dictionary = {}       ## ability id -> times used this battle
var turn_uses: Dictionary = {}  ## ability id -> times used this phase (cleared every phase)
var statuses: Dictionary = {}   ## status id -> {"turns": int, ...}
var move_spent: int = 0         ## movement cost used this turn (for Canto)
var canto_move: int = -1        ## >= 0 while the unit is making its Canto move
var carrying: int = -1          ## id of the ally this unit carries (Rescue)
var carried_by: int = -1        ## id of the unit carrying this one
var revealed: bool = false      ## attacked since its own turn began (Hide)


func stat(key: String) -> int:
	return int(stats.get(key, 0))


func max_hp() -> int:
	return stat("hp")


func move() -> int:
	if canto_move >= 0:
		return canto_move
	return maxi(0, cls.move + move_bonus + status_sum("move"))


## Total of a number that statuses carry in data/abilities.json "statuses" (Chilled: move -2,
## Leaping: might +3).
func status_sum(key: String) -> int:
	var total := 0
	for st in statuses:
		total += int(GameData.statuses.get(st, {}).get(key, 0))
	return total


func move_type() -> StringName:
	return cls.move_type


## Weapon range, widened by passive "range" abilities (Javelin, Longshot, Close Quarters).
func range_min() -> int:
	var r := cls.range_min
	for d in defs_with_effect("range"):
		r = mini(r, int(d.get("range", [r, r])[0]))
	return r


func range_max() -> int:
	var r := cls.range_max
	for d in defs_with_effect("range"):
		r = maxi(r, int(d.get("range", [r, r])[1]))
	return r


func has_trait(t: String) -> bool:
	return cls.traits.has(t)


func weapon() -> Dictionary:
	return cls.weapon_data()


func is_alive() -> bool:
	return hp > 0


## Alive and standing on the board (not being carried).
func is_on_map() -> bool:
	return hp > 0 and carried_by < 0


func has_ability(a: StringName) -> bool:
	return abilities.has(a)


## Definitions of this unit's abilities that use `effect`.
func defs_with_effect(effect: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in abilities:
		var d := Abilities.def(a)
		if str(d.get("effect", "")) == effect:
			out.append(d)
	return out


## First ability id of this unit with `effect`, or &"" if none.
func ability_with_effect(effect: String) -> StringName:
	for a in abilities:
		if Abilities.effect(a) == effect:
			return a
	return &""


## Times `a` can still be used this battle; -1 means unlimited.
func uses_left(a: StringName) -> int:
	var cap := int(Abilities.def(a).get("uses", 0))
	if cap <= 0:
		return -1
	return maxi(0, cap - int(uses.get(String(a), 0)))


func spend_use(a: StringName) -> void:
	uses[String(a)] = int(uses.get(String(a), 0)) + 1
	turn_uses[String(a)] = int(turn_uses.get(String(a), 0)) + 1


func has_status(s: String) -> bool:
	return statuses.has(s)


## Abilities this unit can pick from the battle menu (Drop appears while carrying).
func active_abilities() -> Array[StringName]:
	var out: Array[StringName] = []
	for a in abilities:
		if Abilities.is_active(a) and not bool(Abilities.def(a).get("hidden", false)):
			out.append(a)
	if carrying >= 0:
		out.append(&"drop")
	return out


func refresh_abilities() -> void:
	abilities.clear()
	for a in cls.abilities:  # class signature abilities (promoted classes)
		if not abilities.has(a):
			abilities.append(a)
	if record != null:
		for a in record.abilities():
			if not abilities.has(a):
				abilities.append(a)
	for a in extra_abilities:
		if not abilities.has(a):
			abilities.append(a)


## Re-read stats from the record after a level-up, keeping damage taken.
func sync_from_record() -> void:
	if record == null:
		refresh_abilities()
		return
	var lost := max_hp() - hp
	stats = record.effective_stats()
	level = record.level
	move_bonus = record.move_bonus()
	hp = maxi(1, max_hp() - lost)
	refresh_abilities()
