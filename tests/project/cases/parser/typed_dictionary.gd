extends RefCounted

## `Dictionary[K, V]` is a dictionary like `Dictionary`: keys read through a dot are not renamed.
## So is a variable that `:=` gives what a function returns, which is declared to be a Dictionary,
## or what a variable or a constant holds which is one. A member of a named class is one as well,
## reached through anything declared to be of that class. So is what such a function returns when
## it is read straight away, and what a method returns which every method of that name is declared
## to return as a Dictionary.

var td_health : int = 1
var td_plain : Dictionary = { "td_health": 5 }
var td_typed : Dictionary[String, int] = { "td_health": 10 }
var td_holder : CnBase = CnBase.new()

func total(td_values : Dictionary[String, int]) -> int:
	return td_values.td_health + td_health

func td_read() -> Dictionary:
	return { "td_health": 20 }

func td_read_typed() -> Dictionary[String, int]:
	return { "td_health": 30 }

func td_object() -> td_inner:
	return td_inner.new()

class td_inner:
	var td_health : int = 40

class TdBase:
	var td_data : Dictionary = { "td_health": 100 }

class TdDerived extends TdBase:
	func td_derived_read() -> int:
		return td_data.td_health

class TdFurther extends TdDerived:
	func td_further_read() -> int:
		return self.td_data.td_health + td_data.td_health

func run_case() -> String:
	if td_plain.td_health != 5:
		return "plain"
	if td_typed.td_health != 10:
		return "typed member"
	if total(td_typed) != 11:
		return "typed parameter"
	var read := td_read()
	var read_typed := td_read_typed()
	var later := td_read_later()
	if read.td_health != 20 or read_typed.td_health != 30 or later.td_health != 50:
		return "a variable given what a function returns: %s %s %s" % [read, read_typed, later]
	var later_again := td_read_later(); later_again.td_health += 1
	if later_again.td_health != 51:
		return "a variable given what a function returns, with a semicolon after it: %s" % later_again
	var inferred := { "td_health": 60 }
	if inferred.td_health != 60:
		return "a variable given a dictionary with :="
	var made := CnBase.td_make()
	if made.td_health != 70:
		return "a variable given what a static function of another class returns: %s" % made
	var made_object := CnBase.cn_make(80)
	if made_object.cn_size != 80:
		return "a variable given an object a static function of another class returns"
	var table := CnBase.td_table
	var constant := CnBase.TD_CONSTANT
	var same := td_plain
	if table.td_health != 110 or constant.td_health != 120 or same.td_health != 5:
		return "a variable given a dictionary that a variable or a constant holds: %s %s %s" % [table, constant, same]
	# A member of a named class, reached through what is declared to be of that class, here or elsewhere
	var untyped = self
	if td_holder.td_member.td_health != 130 or untyped.td_holder.td_member.td_health != 130:
		return "a dictionary that a member of a named class holds: %s" % td_holder.td_member
	var settings := Boot.boot_settings()
	if settings.boot_level != 90:
		return "a variable given what a function of an autoload returns: %s" % settings
	if TdDerived.new().td_derived_read() != 100 or TdFurther.new().td_further_read() != 200:
		return "a dictionary that an inner class has from the inner class it extends"
	# What a function returns, read without a variable, and what a method of an object returns
	if td_read().td_health != 20 or self.td_read().td_health != 20 or CnBase.td_make().td_health != 70:
		return "what a function returns, read through a dot"
	var info := td_holder.td_info()
	if td_holder.td_info().td_health != 140 or info.td_health != 140:
		return "what a method of an object returns: %s" % info
	# Not a dictionary, whose member is renamed along with the one it is
	var object := td_object()
	if object.td_health != 40:
		return "a variable given an object a function returns"
	return "ok"

func td_read_later() -> Dictionary:
	return { "td_health": 50 }
