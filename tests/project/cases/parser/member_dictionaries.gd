extends RefCounted

## A member declared to be a Dictionary, or set to one where it is declared, holds keys and no members,
## also where it is read from something else, as in `other.md_draft.md_mode`.

const SELF := preload("res://cases/parser/member_dictionaries.gd")

var md_draft := {}
var md_typed : Dictionary = {}
var md_mode : String = "member"

func run_case() -> String:
	var other = SELF.new()
	other.md_draft = {"md_mode": "key"}
	other.md_typed = {"md_mode": "typed"}
	if other.md_draft.md_mode != "key":
		return "inferred"
	if other.md_typed.md_mode != "typed":
		return "typed"
	if md_mode != "member":
		return "member"
	return "ok"
