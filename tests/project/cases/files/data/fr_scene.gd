extends Node

@export_file var fr_next : String = ""

func fr_value() -> int:
	return get_node("Child").fr_value()
