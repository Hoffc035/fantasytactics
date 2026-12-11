class_name SaveSystem
extends RefCounted
## Local save/load of a WorldState as JSON under user://saves/.
## Bump WorldState.VERSION and add a step to _migrate() when the format changes.

const SAVE_DIR := "user://saves/"


static func slot_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.json" % slot


static func has_save(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))


static func save_world(world: WorldState, slot: int = 0) -> Error:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f == null:
		push_error("Save failed: %s" % error_string(FileAccess.get_open_error()))
		return FileAccess.get_open_error()
	var doc := world.to_dict()
	doc["saved_at"] = Time.get_datetime_string_from_system(true)
	f.store_string(JSON.stringify(doc, "\t"))
	return OK


static func load_world(slot: int = 0) -> WorldState:
	if not has_save(slot):
		return null
	var text := FileAccess.get_file_as_string(slot_path(slot))
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Save file is corrupt: %s" % slot_path(slot))
		return null
	return WorldState.from_dict(_migrate(parsed))


static func delete_save(slot: int = 0) -> void:
	if has_save(slot):
		DirAccess.remove_absolute(slot_path(slot))


static func _migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 1))
	if v < 2:
		# v2 added the world map: parties (made at the start node by WorldState.party())
		# and visited nodes.
		d["parties"] = d.get("parties", {})
		d["visited"] = d.get("visited", [])
		v = 2
	d["version"] = v
	return d
