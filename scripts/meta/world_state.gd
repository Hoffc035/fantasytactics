class_name WorldState
extends RefCounted
## The persistent world: roster, challenge progress, currency and where each party
## stands on the world map. One WorldState is one save slot. Everything here
## round-trips through to_dict()/from_dict() so it can be saved locally now and synced
## to a co-op host or server later.
##
## Parties are keyed by player slot ("0" offline). In co-op each player would keep a
## party (its node and the roster uids it deploys); a challenge would be fought by
## the parties standing on its node. The world map rules live in WorldMap.

const VERSION := 2
const RECRUIT_NAMES := {
	"warrior": ["Garran", "Hilde", "Torvik", "Maeve"],
	"mage": ["Corwin", "Selis", "Odile", "Fennick"],
	"archer": ["Tamsin", "Rook", "Elowen", "Bram"],
	"spearman": ["Aldric", "Yara", "Gideon", "Sabine"],
	"cavalry": ["Roland", "Isolde", "Percival", "Nessa"],
	"thief": ["Mica", "Jory", "Vex", "Linnet"],
}

var version: int = VERSION
var world_day: int = 1                 ## world clock (placeholder for timed events)
var gold: int = 0
var roster: Array[UnitRecord] = []
var challenge_progress: Dictionary = {}  ## challenge id -> {"clears": int, "best_turns": int}
var flags: Dictionary = {}               ## free-form story / unlock flags
var parties: Dictionary = {}             ## player slot (String) -> {"node": String, "members": Array of uids}
var visited: Array = []                  ## world map node ids any party has stood on


static func new_game() -> WorldState:
	var w := WorldState.new()
	w.gold = 500
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var names := {"warrior": "Brannoc", "mage": "Ilsa", "archer": "Wren",
		"spearman": "Doran", "cavalry": "Kestrel", "thief": "Pip"}
	for cid in GameData.class_order:
		w.roster.append(UnitRecord.create(StringName(cid), str(names.get(cid, cid.capitalize())), 1, rng))
	w.party(0)
	w.mark_visited(WorldMap.start_node())
	return w


## The party for a player slot, created at the map's start node with the first
## roster units if it does not exist yet.
func party(slot: int = 0) -> Dictionary:
	var key := str(slot)
	if not parties.has(key):
		var members: Array = []
		for r in roster:
			if members.size() < WorldMap.max_party():
				members.append(r.uid)
		parties[key] = {"node": WorldMap.start_node(), "members": members}
	var p: Dictionary = parties[key]
	if WorldMap.node(str(p.get("node", ""))).is_empty():
		p["node"] = WorldMap.start_node()  # node removed from the data: back to start
	return p


func party_node(slot: int = 0) -> String:
	return str(party(slot)["node"])


func set_party_node(slot: int, node_id: String) -> void:
	party(slot)["node"] = node_id


## Units in a party, in deploy order. Drops uids that are no longer in the roster.
func party_members(slot: int = 0) -> Array[UnitRecord]:
	var out: Array[UnitRecord] = []
	var p := party(slot)
	var kept: Array = []
	for uid in p.get("members", []):
		var r := find_unit(str(uid))
		if r != null and not kept.has(r.uid):
			out.append(r)
			kept.append(r.uid)
	p["members"] = kept
	return out


func in_party(uid: String, slot: int = 0) -> bool:
	return party(slot).get("members", []).has(uid)


## Adds or removes a unit from the party. Returns false if the party is full.
func toggle_party_member(uid: String, slot: int = 0) -> bool:
	var members: Array = party(slot)["members"]
	if members.has(uid):
		members.erase(uid)
		return true
	if members.size() >= WorldMap.max_party() or find_unit(uid) == null:
		return false
	members.append(uid)
	return true


func mark_visited(node_id: String) -> void:
	if node_id != "" and not visited.has(node_id):
		visited.append(node_id)


## Hires a new unit for `cost` gold. Joins the party if there is room. Null if too poor.
func recruit(class_id: String, level: int, cost: int, slot: int = 0) -> UnitRecord:
	if gold < cost or not GameData.classes.has(StringName(class_id)):
		return null
	gold -= cost
	var r := UnitRecord.create(StringName(class_id), _recruit_name(class_id), level)
	roster.append(r)
	var members: Array = party(slot)["members"]
	if members.size() < WorldMap.max_party():
		members.append(r.uid)
	return r


func _recruit_name(class_id: String) -> String:
	var used := {}
	for r in roster:
		used[r.display_name] = true
	for n in RECRUIT_NAMES.get(class_id, []):
		if not used.has(n):
			return n
	var c: UnitClassDef = GameData.classes.get(StringName(class_id))
	var base := c.display_name if c else class_id.capitalize()
	var i := 2
	while used.has("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]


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
## Returns the gold earned.
func apply_battle_result(challenge: Dictionary, result: Dictionary) -> int:
	var reward := 0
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
		var first_clear := int(prog["clears"]) == 0
		prog["clears"] = int(prog["clears"]) + 1
		var turns := int(result.get("turns", 0))
		if int(prog["best_turns"]) == 0 or turns < int(prog["best_turns"]):
			prog["best_turns"] = turns
		challenge_progress[cid] = prog
		reward = int(challenge.get("reward_gold", 0))
		if not first_clear:
			reward = int(challenge.get("repeat_reward_gold", reward / 4))
		gold += reward
	var loot := int(result.get("loot_gold", 0))  # Steal, chests
	gold += loot
	reward += loot
	world_day += 1
	return reward


func to_dict() -> Dictionary:
	var units: Array = []
	for r in roster:
		units.append(r.to_dict())
	return {"version": VERSION, "world_day": world_day, "gold": gold, "roster": units,
		"challenge_progress": challenge_progress, "flags": flags, "parties": parties, "visited": visited}


static func from_dict(d: Dictionary) -> WorldState:
	var w := WorldState.new()
	w.version = int(d.get("version", VERSION))
	w.world_day = int(d.get("world_day", 1))
	w.gold = int(d.get("gold", 0))
	for u in d.get("roster", []):
		w.roster.append(UnitRecord.from_dict(u))
	w.challenge_progress = d.get("challenge_progress", {})
	w.flags = d.get("flags", {})
	w.parties = d.get("parties", {})
	w.visited = d.get("visited", [])
	w.party(0)  # older saves have no party: make one at the start node
	return w
