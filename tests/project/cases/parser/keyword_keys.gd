extends RefCounted

## A key of a dictionary that is a keyword, read with a dot as in `option.var`, is no declaration. It
## once broke the scopes of the functions after it, whose parameters were renamed where they are
## declared but not where they are used.

func kk_make(option : Dictionary) -> Dictionary:
	var item := {}
	item.merge({"name": option.var})
	item["kind"] = str(option.class)
	return item

func kk_label(new_label : String, item : Dictionary) -> String:
	return new_label + ":" + item["name"] + ":" + item["kind"]

func run_case() -> String:
	var item := kk_make({"var": "speed", "class": "float"})
	if kk_label("set", item) != "set:speed:float":
		return kk_label("set", item)
	return "ok"
