extends Node

## A member given alone to get() or the like no longer finds what gets renamed, when a scene sets it
## to a name. GDMaim warns about it when it exports, which the default configuration looks for in the
## output of the export.

@export var nsc_setting : StringName = &""
var nsc_volume : int = 3

func nsc_read() -> Variant:
	return get(nsc_setting)

func run_case() -> String:
	return "ok"
