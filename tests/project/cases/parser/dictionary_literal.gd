extends RefCounted

## A variable set to a dictionary literal is a Dictionary without saying so:
## `stats.dl_speed` reads a key, not the member of the same name. So is one declared without a type,
## or as a Variant, that the script only ever sets to a dictionary literal or to null.

var dl_speed : int = 1
var dl_defaults = { "dl_speed": 2 }
var dl_later : Variant = null
var dl_untyped
var dl_mixed : Variant = null

func dl_fill() -> void:
	dl_later = {dl_speed = 3}
	self.dl_untyped = {
		dl_speed = 5,
	}
	dl_mixed = {dl_speed = 7}
	dl_mixed = self

func dl_clear() -> void:
	dl_later = null

func run_case() -> String:
	var stats = { "dl_speed": 4, "dl_label": "fast" }
	if stats.dl_speed != 4 or stats.dl_label != "fast":
		return "local"
	stats.dl_speed = 6
	if stats["dl_speed"] != 6:
		return "write through the dot went to another key: " + str(stats.keys())
	if dl_defaults.dl_speed != 2:
		return "member"
	var later = null
	later = {dl_speed = 8}
	if later.dl_speed != 8:
		return "local set to a dictionary after it is declared"
	dl_fill()
	if dl_later.dl_speed != 3:
		return "Variant member set to a dictionary in a function: " + str(dl_later.keys())
	if dl_untyped.dl_speed != 5:
		return "untyped member set to a dictionary through self: " + str(dl_untyped.keys())
	# Also set to an object, so it is no dictionary and dl_speed is the member
	if dl_mixed.dl_speed != 1:
		return "member set to a dictionary and to an object"
	dl_clear()
	return "ok" if dl_speed == 1 else "dl_speed"
