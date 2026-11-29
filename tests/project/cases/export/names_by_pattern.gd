extends Node

## A function that reads the names of members from get_script_method_list() or the like, and picks
## some of them by a part of their name, no longer finds those that get renamed. GDMaim warns about it
## when it exports, which the configurations look for in the output of the export, unless what it
## picks keeps its name. The function that would not find them is never called.

static func np_read_first() -> int:
	return 1

static func np_locked_first() -> int: ##LOCK_SYMBOLS
	return 2

func np_not_run() -> int:
	var found : int = 0
	for method in get_script().get_script_method_list():
		var name : String = method["name"]
		if name.begins_with("np_read_"):
			found += 1
		if name.ends_with("_first"):
			found += 1
		# Not warned about: what only a locked method has, or nothing has
		if name.begins_with("np_locked_") or name.begins_with("res://"):
			found += 1
	return found

# Not warned about: a function that does not read the names of members
func np_elsewhere(text : String) -> bool:
	return text.begins_with("np_read_")

# A function that looks for the name it is given among the names of members
static func np_find(script : Script, method_name : String) -> Dictionary:
	for method in script.get_script_method_list():
		if method.name == method_name or method_name == method["name"]:
			return method
	return {}

func np_compare(node : Node, wanted : String) -> bool:
	return node.name == wanted

func np_look_up() -> bool:
	# Warned about: a name that gets renamed given to it
	var found : Dictionary = np_find(get_script(), "np_read_first")
	# Not warned about: a name that keeps its name or that nothing has, or one given to a function that
	# does not read the names of members
	return found.is_empty() and np_find(get_script(), "np_locked_first").is_empty() and np_find(get_script(), "np_unknown").is_empty() and np_compare(self, "np_read_first")

# What the warning asks for, which has the names it is given renamed as well
##OBFUSCATE_STRING_PARAMETERS method_name
static func np_find_hinted(script : Script, method_name : String) -> bool:
	for method in script.get_script_method_list():
		if method.name == method_name:
			return true
	return false

func run_case() -> String:
	if !np_find_hinted(get_script(), "np_read_first"):
		return "a name given to a parameter with a hint"
	return "ok"
