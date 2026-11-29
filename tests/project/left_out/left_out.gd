extends RefCounted

## Left out of the export by the configuration `verify`, which checks the exported scripts. Godot finds it
## all the same in the folder of the project, where it names a class by the name it has before it is
## renamed. The export has to check what is exported alone, and not report this script. No case loads it.

func left_out() -> CnBase:
	return null
