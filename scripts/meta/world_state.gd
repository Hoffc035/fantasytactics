class_name WorldState
extends RefCounted
## The persistent world: roster, challenge progress and currency. One WorldState is one
## save slot. Everything here round-trips through to_dict()/from_dict() so it can be
## saved locally now and synced to a co-op host or server later.

const VERSION := 1

var version: int = VERSION
var world_day: int = 1                 ## world clock (placeholder for timed events)
var gold: int = 0
var roster: Array[UnitRecord] = []
var challenge_progress: Dictionary = {}  ## challenge id -> {"clears": int, "best_turns": int}
var flags: Dictionary = {}               ## free-form story / unlock flags


static func new_game() -> WorldState:
	var w := WorldState.new()
	w.gold = 500
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var names := {"warrior": "Brannoc", "mage": "Ilsa", "archer": "Wren",
		"spearman": "Doran", "cavalry": "Kestrel", "thief": "Pip"}
	for cid in GameData.class_order:
		w.roster.append(UnitRecord.create(StringName(cid), str(names.get(cid, cid.capitalize())), 1, rng))
	return w


func find_unit(uid: String) -> UnitRecord:
	for r in roster:
		if r.uid == uid:
			return r
	return null


func is_cleared(challenge_id: String) -> bool:
	return int(challenge_progress.get(challenge_id, {}).get("clears", 0)) > 0


func is_unlocked(ch: Dictionary) -> bool:
	for req in ch.get("requires", []):
		if not is_cleared(str(req)):
			return false
	return true


## Called by Session when a challenge battle ends. `result` comes from BattleState.result().
func apply_battle_result(challenge: Dictionary, result: Dictionary) -> void:
	var won: bool = bool(result.get("won", false))
	for entry in result.get("units", []):
		var r := find_unit(str(entry.get("uid", "")))
		if r == null:
			continue
		if entry.has("record"):
			# The battle fought with a copy; take its XP, levels and kills.
			var updated := UnitRecord.from_dict(entry["record"])
			roster[roster.find(r)] = updated
			r = updated
		r.battles += 1
		r.injured = not bool(entry.get("survived", true))
	if won and not challenge.is_empty():
		var cid := str(challenge.get("id", ""))
		var prog: Dictionary = challenge_progress.get(cid, {"clears": 0, "best_turns": 0})
		prog["clears"] = int(prog["clears"]) + 1
		var turns := int(result.get("turns", 0))
		if int(prog["best_turns"]) == 0 or turns < int(prog["best_turns"]):
			prog["best_turns"] = turns
		challenge_progress[cid] = prog
		gold += int(challenge.get("reward_gold", 0))
	gold += int(result.get("loot_gold", 0))  # Steal, chests
	world_day += 1


func to_dict() -> Dictionary:
	var units: Array = []
	for r in roster:
		units.append(r.to_dict())
	return {"version": VERSION, "world_day": world_day, "gold": gold, "roster": units,
		"challenge_progress": challenge_progress, "flags": flags}


static func from_dict(d: Dictionary) -> WorldState:
	var w := WorldState.new()
	w.version = int(d.get("version", VERSION))
	w.world_day = int(d.get("world_day", 1))
	w.gold = int(d.get("gold", 0))
	for u in d.get("roster", []):
		w.roster.append(UnitRecord.from_dict(u))
	w.challenge_progress = d.get("challenge_progress", {})
	w.flags = d.get("flags", {})
	return w
