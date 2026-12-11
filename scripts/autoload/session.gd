extends Node
## Autoload "Session": owns the current WorldState and moves between the world map and
## battles. Saves automatically after every challenge, trip and purchase.

const WORLD_SCENE := "res://scenes/world.tscn"
const BATTLE_SCENE := "res://scenes/battle.tscn"

var world: WorldState
var save_slot: int = 0
var coop := CoopSession.new()

## Set before switching to the battle scene:
## {"map_id": String, "challenge_id": String ("" for test maps), "roster_uids": Array}
var pending_battle: Dictionary = {}
var last_result: Dictionary = {}


func _ready() -> void:
	world = SaveSystem.load_world(save_slot)
	if world == null:
		world = WorldState.new_game()


func save() -> void:
	SaveSystem.save_world(world, save_slot)


func new_game() -> void:
	world = WorldState.new_game()
	save()


## The player slot this machine controls (always 0 offline).
func slot() -> int:
	return coop.local_slot


## Units that will deploy for a challenge: the local party in its order, healthy units
## first. Falls back to the whole roster if the party is empty.
func deploy_list() -> Array[UnitRecord]:
	var pool := world.party_members(slot())
	if pool.is_empty():
		pool = world.roster
	var list: Array[UnitRecord] = []
	for r in pool:
		if not r.injured:
			list.append(r)
	for r in pool:
		if r.injured:
			list.append(r)
	return list


## Moves the local party to a world map node. Returns {"path": Array[String],
## "messages": Array[String]}; the path is empty if the node can't be reached.
func travel(node_id: String) -> Dictionary:
	var route := WorldMap.path(world, world.party_node(slot()), node_id)
	var msgs: Array[String] = []
	if route.size() >= 2:
		world.set_party_node(slot(), node_id)
		for id in route:
			msgs.append_array(WorldMap.arrive(world, id))
		save()
	return {"path": route, "messages": msgs}


## Hires a unit at the town the local party stands in. Null if not possible.
func recruit(class_id: String) -> UnitRecord:
	var n := WorldMap.node(world.party_node(slot()))
	if not n.has("recruit_cost"):
		return null
	var r := world.recruit(class_id, int(n.get("recruit_level", 1)), int(n["recruit_cost"]), slot())
	if r != null:
		save()
	return r


func start_challenge(challenge_id: String) -> void:
	var ch := GameData.challenge(challenge_id)
	pending_battle = {"map_id": str(ch.get("map", "")), "challenge_id": challenge_id}
	get_tree().change_scene_to_file(BATTLE_SCENE)


func start_test_map(map_id: String) -> void:
	pending_battle = {"map_id": map_id, "challenge_id": ""}
	get_tree().change_scene_to_file(BATTLE_SCENE)


## Builds the BattleState for pending_battle.
func build_battle() -> BattleState:
	var map: Dictionary = GameData.maps.get(str(pending_battle.get("map_id", "")), {})
	var cid := str(pending_battle.get("challenge_id", ""))
	if cid == "":
		return BattleState.from_map(map)
	var ch := GameData.challenge(cid)
	# Fight with copies so an abandoned battle leaves the roster untouched; the
	# updated copies are written back by WorldState.apply_battle_result().
	var copies: Array = []
	for r in deploy_list():
		copies.append(UnitRecord.from_dict(r.to_dict()))
	return BattleState.from_map(map, copies, int(ch.get("enemy_level_bonus", 0)))


## Called by the battle scene when the player leaves a finished (or abandoned) battle.
func finish_battle(result: Dictionary) -> void:
	last_result = result
	var cid := str(pending_battle.get("challenge_id", ""))
	if cid != "" and not result.is_empty():
		var ch := GameData.challenge(cid)
		last_result["challenge_id"] = cid
		last_result["gold"] = world.apply_battle_result(ch, result)
		if not bool(GameData.rules.get("permadeath", false)):
			for r in world.roster:
				r.injured = false  # placeholder: everyone recovers between battles
		save()
	pending_battle = {}
	get_tree().change_scene_to_file(WORLD_SCENE)
