extends Node

## The members that GDMaim warns would no longer be found once renamed keep their names, with Keep Warned
## Names on, which the configurations with the feature "kept" have. Every other member still gets renamed,
## as does one whose string a hint has renamed as well.

@export var kn_setting : StringName = &""
var kn_volume : int = 3
var kn_direct : int = 1
var kn_slot_head : int = 2
var kn_wrapped : int = 4
var kn_level : int = 0
var kn_hinted : int = 5
var kn_plain : int = 6

func kn_answer() -> int:
	return 7

func kn_read_one() -> int:
	return 8

func kn_read() -> Variant:
	return get(kn_setting)

func kn_wrap(property : String) -> Variant:
	return get(property)

func kn_slot(slot : String) -> Variant:
	var property : String = "kn_slot_" + slot
	return get(property)

func kn_make() -> Array:
	return [{kn_level = 9}]

func kn_reads() -> int:
	var count : int = 0
	for method in get_method_list():
		if method.name.begins_with("kn_read_"):
			count += 1
	return count

func kn_levels() -> int:
	var total : int = 0
	for item in kn_make():
		total += item.kn_level
	return total

func run_case() -> String:
	if !OS.has_feature("kept"):
		return "ok"
	if get("kn_direct") != 1:
		return "a name given as a string"
	if call("kn_answer") != 7:
		return "a method given as a string"
	if kn_reads() != 1:
		return "a name picked by how it begins"
	if kn_slot("head") != 2:
		return "a name built from a string"
	if kn_wrap("kn_wrapped") != 4:
		return "a name given through a function"
	if kn_levels() != 9:
		return "a key read like a member"
	var scene : Node = load("res://cases/export/kept_names.tscn").instantiate()
	var value : Variant = scene.kn_read()
	scene.free()
	if value != 3:
		return "a name that a scene gives"
	if get("kn_hinted") != 5: ##OBFUSCATE_STRINGS
		return "a string a hint renames"
	var names : Array = get_property_list().map(func(property : Dictionary) -> String: return property.name)
	if names.has("kn_plain") or names.has("kn_hinted"):
		return "a name that is not warned about keeps its name"
	return "ok"
