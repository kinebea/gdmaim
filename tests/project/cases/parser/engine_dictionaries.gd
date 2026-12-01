extends RefCounted

## The engine gives dictionaries whose keys are read with a dot, from things of no known type:
## `connection.callable` for each of `get_incoming_connections()`, `now.year` of
## `Time.get_datetime_dict_from_system()`. Those keys keep their names, also where a script has a
## member of that name.

signal ed_changed

var callable : int = 1
var year : int = 2
var weekday : int = 3
var major : int = 4
var physical : int = 5

func _on_ed_changed() -> void:
	pass

func run_case() -> String:
	if callable + year + weekday + major + physical != 15:
		return "members"
	ed_changed.connect(_on_ed_changed)
	var found := false
	for connection in ed_changed.get_connections():
		if connection.callable == _on_ed_changed:
			found = true
	if !found:
		return "callable"
	var now = Time.get_datetime_dict_from_system()
	if now.year < 2000 or now.weekday > 6:
		return "date"
	var version = Engine.get_version_info()
	if version.major != 4:
		return "version"
	var memory = OS.get_memory_info()
	if typeof(memory.physical) != TYPE_INT:
		return "memory"
	return "ok"
