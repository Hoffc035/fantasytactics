extends Node
## Autoload "Session": owns the current WorldState and moves between the world hub and
## battles. Saves automatically after every challenge.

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


## Units that will deploy for a challenge: roster order, healthy units first.
func deploy_list() -> Array[UnitRecord]:
	var list: Array[UnitRecord] = []
	for r in world.roster:
		if not r.injured:
			list.append(r)
	for r in world.roster:
		if r.injured:
			list.append(r)
	return list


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
		world.apply_battle_result(ch, result)
		if not bool(GameData.rules.get("permadeath", false)):
			for r in world.roster:
				r.injured = false  # placeholder: everyone recovers between battles
		save()
	pending_battle = {}
	get_tree().change_scene_to_file(WORLD_SCENE)
