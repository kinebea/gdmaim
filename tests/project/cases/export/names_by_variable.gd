extends Node

## A function that gives get() or the like a name that is not written out, which it builds from a
## string and something else or takes from a list of strings, no longer finds the members that get
## renamed. GDMaim warns about it when it exports, which the configurations look for in the output of
## the export, unless what it would find keeps its name. The functions that would not find them are
## never called.

var nv_slot_head : int = 1
var nv_slot_feet : int = 2
var nv_speed : float = 3.0
var nv_locked_slot_hand : int = 4 ##LOCK_SYMBOLS

func nv_not_run(slot : String) -> int:
	var property : String = "nv_slot_" + slot if slot.length() > 1 else "nv_slot_" + slot.to_lower()
	return get(property) + get(slot + "_feet")

func nv_not_run_either() -> float:
	var total : float = 0.0
	for property in ["nv_speed", "nv_unknown"]:
		total += get(property)
	return total

# Not warned about: what only a locked member has, strings that are printed, and a name written out
func nv_not_run_at_all(slot : String) -> int:
	var hand : int = get("nv_locked_slot_" + slot)
	print("nv_slot_" + slot, "nv_speed")
	return hand + get("nv_slot_head")

# Not warned about: a function that gives no name that is not written out
func nv_elsewhere(slot : String) -> String:
	return "nv_slot_" + slot + str(["nv_speed"])

# Not warned about: what is outside a function, like a property and its setter, which does not call
# set(), and a property that comes after a function which gives a name
var nv_setter_label : String = "nv_speed"
var nv_with_setter : int = 0:
	set(value):
		nv_with_setter = value
		nv_setter_label = "nv_slot_head"

func nv_gives_a_name(property : String) -> Variant:
	return get(property)

var nv_after_a_function : String = "nv_speed"

func run_case() -> String:
	return "ok"

func nv_from_other(holder : Node, property := &"nv_speed") -> Variant:
	return holder.get(property)

# Not warned about: get() of a Dictionary, or of something of no known type, which may be one
func nv_from_dictionary(stats : Dictionary, key := "nv_speed") -> Variant:
	return stats.get(key)

func nv_from_untyped(other, key := "nv_speed") -> Variant:
	return other.get(key)

func nv_from_autoload(slot : String) -> Variant:
	return Boot.get("nv_slot_" + slot)

# Warned about: a name given to a function that gives it to get(), but not a string that is no name
func nv_through_a_function() -> Variant:
	return nv_gives_a_name("nv_speed") if nv_gives_a_name("nv_unknown") else nv_gives_a_name("nv_locked_slot_hand")

# Not warned about: what a Callable is called with, which is no name, also given through a function
func nv_calls_back(callback : Callable, value : Variant) -> Variant:
	return callback.call(value)

func nv_through_a_callable(callback : Callable, other) -> Variant:
	var label : String = "nv_only_called"
	return callback.call(label) if other else other.call(label)

func nv_through_a_wrapper(callback : Callable) -> Variant:
	return nv_calls_back(callback, "nv_only_called")

var nv_only_called : int = 5
