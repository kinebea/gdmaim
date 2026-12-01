extends RefCounted

## A key of a dictionary read with a dot, from something whose type is not known, gets renamed when a
## member somewhere has that name, so the read no longer finds the key. GDMaim warns about it once by
## name when it exports, when the name is written as the key of a dictionary somewhere as well. Those
## reads are never run.

var km_level : int = 1
var km_power : int = 2
var km_other : int = 3
var km_locked : int = 4 ##LOCK_SYMBOLS
var km_typed : Dictionary = {}
var km_holder : RefCounted = null

func km_make() -> Array:
	return [{km_level = 3, km_locked = 5}, {"km_power": 4}]

func km_not_run(items : Array, other) -> int:
	var total : int = 0
	for item in items:
		total += item.km_level
	var first = items[0]
	total += first.km_power
	total += items[0].km_level
	# Not warned about: a member of this script, a name that is no key, one that keeps its name, a Dictionary,
	# what ClassName.new() makes, a member that is declared with a type
	total += km_level + self.km_power
	total += other.km_other
	total += other.km_locked
	total += km_typed.km_level
	var fresh = RefCounted.new()
	total += fresh.km_level
	total += other.km_holder.km_level
	return total

func run_case() -> String:
	var made : Array = km_make()
	if !made[0].has("km_level") or !made[1].has("km_power"):
		return "keys: " + str(made)
	return "ok"

const KM_CATALOG := preload("res://cases/export/keys_catalog.json")
var km_slots : int = 6

func km_not_run_either() -> int:
	return KM_CATALOG.data.km_slots.size()
