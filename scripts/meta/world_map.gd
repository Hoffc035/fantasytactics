class_name WorldMap
extends RefCounted
## Rules for the persistent world map (data/world_map.json). Static data plus pure
## queries against a WorldState, so the same rules can run on a co-op host later.
##
## Travel rules:
## - Parties move along links between nodes.
## - A battle node can only be entered once its challenge's `requires` are cleared.
## - A battle node blocks travel past it until its challenge is cleared.
## - Nodes next to anywhere you can reach are shown as unexplored ("?").

const TYPE_TOWN := "town"
const TYPE_BATTLE := "battle"
const TYPE_CAMP := "camp"
const TYPE_LANDMARK := "landmark"

## node_status() values
const HIDDEN := "hidden"        ## not shown at all
const UNKNOWN := "unknown"      ## shown as "?", not reachable yet
const LOCKED := "locked"        ## battle whose required challenges are not cleared
const OPEN := "open"            ## battle you can fight
const CLEARED := "cleared"      ## battle you have won
const PLACE := "place"          ## reachable town / camp / landmark

static var _def: Dictionary = {}
static var _nodes: Dictionary = {}   ## id -> node Dictionary
static var _order: Array[String] = []
static var _adj: Dictionary = {}     ## id -> Array[String]


static func reload() -> void:
	_def = GameData.load_json("world_map.json")
	_nodes.clear()
	_order.clear()
	_adj.clear()
	for n in _def.get("nodes", []):
		var id := str(n.get("id", ""))
		var copy: Dictionary = n.duplicate(true)
		copy["id"] = id
		if str(copy.get("type", "")) == TYPE_BATTLE:
			var ch := GameData.challenge(str(copy.get("challenge", "")))
			if not copy.has("name"):
				copy["name"] = str(ch.get("name", id))
			if not copy.has("description"):
				copy["description"] = str(ch.get("description", ""))
		_nodes[id] = copy
		_order.append(id)
		_adj[id] = [] as Array[String]
	for l in _def.get("links", []):
		var a := str(l[0])
		var b := str(l[1])
		if _adj.has(a) and _adj.has(b):
			_adj[a].append(b)
			_adj[b].append(a)
		else:
			push_error("world_map.json: bad link %s - %s" % [a, b])


static func _ensure() -> void:
	if _def.is_empty():
		reload()


static func data() -> Dictionary:
	_ensure()
	return _def


static func node_ids() -> Array[String]:
	_ensure()
	return _order


static func node(id: String) -> Dictionary:
	_ensure()
	return _nodes.get(id, {})


static func links() -> Array:
	_ensure()
	return _def.get("links", [])


static func neighbors(id: String) -> Array[String]:
	_ensure()
	var out: Array[String] = []
	out.assign(_adj.get(id, []))
	return out


static func start_node() -> String:
	_ensure()
	return str(_def.get("start", _order[0] if not _order.is_empty() else ""))


static func max_party() -> int:
	_ensure()
	return int(_def.get("max_party", 6))


static func size() -> Vector2:
	_ensure()
	var s: Array = _def.get("size", [1600, 1000])
	return Vector2(float(s[0]), float(s[1]))


static func pos(id: String) -> Vector2:
	var p: Array = node(id).get("pos", [0, 0])
	return Vector2(float(p[0]), float(p[1]))


static func node_type(id: String) -> String:
	return str(node(id).get("type", ""))


static func challenge_id(id: String) -> String:
	return str(node(id).get("challenge", ""))


static func challenge_of(id: String) -> Dictionary:
	var cid := challenge_id(id)
	return GameData.challenge(cid) if cid != "" else {}


## The node that holds a challenge, or "".
static func node_for_challenge(cid: String) -> String:
	for id in node_ids():
		if challenge_id(id) == cid:
			return id
	return ""


static func can_enter(world: WorldState, id: String) -> bool:
	if node_type(id) != TYPE_BATTLE:
		return true
	var ch := challenge_of(id)
	return not ch.is_empty() and world.is_unlocked(ch)


static func blocks_passage(world: WorldState, id: String) -> bool:
	return node_type(id) == TYPE_BATTLE and not world.is_cleared(challenge_id(id))


## Every node a party could stand on: flood fill from the start node that enters
## enterable nodes and does not continue past uncleared battles.
static func reachable(world: WorldState) -> Dictionary:
	var start := start_node()
	var seen := {start: true}
	var queue: Array[String] = [start]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur != start and blocks_passage(world, cur):
			continue
		for n in neighbors(cur):
			if not seen.has(n) and can_enter(world, n):
				seen[n] = true
				queue.append(n)
	return seen


static func node_status(world: WorldState, id: String, reach: Dictionary = {}) -> String:
	if reach.is_empty():
		reach = reachable(world)
	if reach.has(id):
		if node_type(id) == TYPE_BATTLE:
			return CLEARED if world.is_cleared(challenge_id(id)) else OPEN
		return PLACE
	for n in neighbors(id):
		if reach.has(n):
			if node_type(id) == TYPE_BATTLE and not can_enter(world, id) and not blocks_passage(world, n):
				return LOCKED
			return UNKNOWN
	return HIDDEN


## All node statuses at once (for drawing).
static func statuses(world: WorldState) -> Dictionary:
	var reach := reachable(world)
	var out := {}
	for id in node_ids():
		out[id] = node_status(world, id, reach)
	return out


## Shortest route from one node to another over reachable nodes, both ends included.
## Empty if there is no route. Routes do not pass through uncleared battles (but a
## party standing on one can walk back out).
static func path(world: WorldState, from: String, to: String) -> Array[String]:
	var out: Array[String] = []
	var reach := reachable(world)
	if not reach.has(to) or not _nodes.has(from):
		return out
	var prev := {from: ""}
	var queue: Array[String] = [from]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur == to:
			break
		if cur != from and blocks_passage(world, cur):
			continue
		for n in neighbors(cur):
			if not prev.has(n) and reach.has(n):
				prev[n] = cur
				queue.append(n)
	if not prev.has(to):
		return out
	var c := to
	while c != "":
		out.push_front(c)
		c = str(prev[c])
	return out


## Applies what happens when a party arrives at a node. Returns messages to show.
static func arrive(world: WorldState, id: String) -> Array[String]:
	var msgs: Array[String] = []
	var n := node(id)
	world.mark_visited(id)
	var loot := int(n.get("loot_gold", 0))
	var flag := "looted_" + id
	if loot > 0 and not bool(world.flags.get(flag, false)):
		world.flags[flag] = true
		world.gold += loot
		msgs.append("Found %d gold at %s." % [loot, str(n.get("name", id))])
	return msgs
