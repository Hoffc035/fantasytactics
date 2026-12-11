class_name CoopSession
extends RefCounted
## STUB for co-op play. Nothing here talks to the network yet.
##
## The plan this is shaped for: battles are deterministic given (map, units, rng seed),
## and every player input is a plain Dictionary action handed to
## BattleState.apply_action(). So co-op can be lockstep: the host picks the seed, each
## peer sends its actions, everyone applies the same action list in the same order.
## Units carry an `owner` (player slot) so several players can share team 0.
## The persistent world (WorldState) would live on a server; each player's roster is
## their own UnitRecords, and challenges would be fought with units from several rosters.

signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal action_received(peer_id: int, action: Dictionary)

enum Role { OFFLINE, HOST, CLIENT }

var role: Role = Role.OFFLINE
var local_slot: int = 0   ## which player slot (unit owner) this machine controls
var battle_seed: int = 0


func host(_port: int = 7777) -> Error:
	return ERR_UNAVAILABLE  # TODO: ENetMultiplayerPeer or a relay server


func join(_address: String, _port: int = 7777) -> Error:
	return ERR_UNAVAILABLE


## Send a local action to the other peers. Offline this is a no-op.
func send_action(_action: Dictionary) -> void:
	pass


func is_online() -> bool:
	return role != Role.OFFLINE
