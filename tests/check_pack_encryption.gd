extends SceneTree

## Checks that the files of a pack whose paths it is given are encrypted.
## Run by tests/run.sh after an export with an encryption filter:
##   godot --headless -s check_pack_encryption.gd -- <pack> <path without res://>...

func _init() -> void:
	var args : PackedStringArray = OS.get_cmdline_user_args()
	var encrypted : Dictionary = read_encrypted(args[0])
	for path in args.slice(1):
		var result : String = "ok"
		if encrypted.is_empty():
			result = "the files of the pack could not be read"
		elif !encrypted.has(path):
			result = "is not in the pack"
		elif !encrypted[path]:
			result = "is not encrypted"
		print("[CASE] ", "PASS" if result == "ok" else "FAIL", " | encrypted in the pack/", path, " | ", result)
	print("[DONE]")
	quit()

## Whether each file of the pack is encrypted, by its path. Empty for what is no pack of Godot 4
func read_encrypted(pack : String) -> Dictionary:
	var file : FileAccess = FileAccess.open(pack, FileAccess.READ)
	if !file or file.get_32() != 0x43504447: # "GDPC"
		return {}
	var format : int = file.get_32()
	file.seek(file.get_position() + 16) # The version of Godot and the flags of the pack
	file.get_64() # Where the files begin
	# Since the third format, the list of files is at the end of the pack
	var list : int = file.get_64() if format >= 3 else 0
	file.seek(file.get_position() + 64)
	if format >= 3:
		file.seek(list)
	var encrypted : Dictionary = {}
	for i in file.get_32():
		var path : String = file.get_buffer(file.get_32()).get_string_from_utf8()
		file.seek(file.get_position() + 32) # Where it is, its size and its checksum
		encrypted[path.trim_prefix("res://")] = file.get_32() & 1 == 1
	return encrypted
