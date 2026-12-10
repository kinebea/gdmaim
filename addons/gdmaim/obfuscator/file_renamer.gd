extends RefCounted

## Gives the scripts, scenes and resources of the project other paths, all in res:// or in the folder their
## warnings go by, as res://addons, and puts those in place of the old ones where they are written out. A
## file keeps its path when something may find it by one that is not written out where GDMaim can replace
## it: built from a string, as in "res://levels/" + name, or named by the project settings or a data file.

## The files that get other paths, next to those that Godot imports
const RENAMED_EXTENSIONS : PackedStringArray = ["gd", "tscn", "tres", "gdshader"]
## The files read for the paths they name, which keep their paths
const DATA_EXTENSIONS : PackedStringArray = ["json", "cfg", "ini", "txt", "csv", "xml", "yaml", "yml"]
const CHARACTERS : String = "abcdefghijklmnopqrstuvwxyz0123456789"
const NAME_LENGTH : int = 16

static var c_quoted : RegEx = null:
	get:
		if null == c_quoted:
			c_quoted = RegEx.create_from_string("\"((?:res|uid)://[^\"]*)\"")
		return c_quoted

static var c_unquoted : RegEx = null:
	get:
		if null == c_unquoted:
			c_unquoted = RegEx.create_from_string("(?:res|uid)://[^\"'\\s,;)\\]}<>]*")
		return c_unquoted

static var c_uid_attribute : RegEx = null:
	get:
		if null == c_uid_attribute:
			c_uid_attribute = RegEx.create_from_string(" uid=\"uid://[^\"]*\"")
		return c_uid_attribute

var _files : Dictionary # The files that may get another path, by their path
var _kept : Dictionary # The files that keep their path, by their path
var _paths : Dictionary # The new path of each file that gets one, by its path
var _sources : Dictionary # The path of each file that got another, by its new path
var _named : Array # The paths that something names, as [where, line, path, whether by the file it was imported to]
var _imported : Dictionary # The files each imported file was imported to, by its path
var _imported_sources : Dictionary # The imported file of each file one was imported to, by its path
var _imported_paths : Dictionary # The new path of each file an imported file was imported to, by its path
var _built : Dictionary # The beginnings of paths that are built, as [where, line] of the first, by the beginning
var _names : Dictionary # The paths of the files of each name, as "icon.png", by that name
var _folders : Dictionary # The folders whose files keep their paths, as [where, line, the name] of the first, by the folder
var _encryption_filters : Array # The patterns for the paths that are encrypted, and for those that are not, if the pack is encrypted
var _kept_encrypted : PackedStringArray # The files that keep their paths for the pack to have them encrypted or not as before


func _init(files : PackedStringArray) -> void:
	for path in files:
		_files[path] = true


func is_renamed_file(path : String) -> bool:
	return _files.has(path)


## Adds a file that Godot imports, as an image, with the files it was imported to, which get other paths
## along with it
func add_imported(path : String, imported_to : PackedStringArray) -> void:
	_files[path] = true
	_imported[path] = imported_to
	for file in imported_to:
		_imported_sources[file] = path


## Whether the file is one that Godot imports and that gets another path
func is_renamed_import(path : String) -> bool:
	return _imported.has(path) and _paths.has(path)


## The path that the file an imported file was imported to gets, which is its own if that one keeps its path
func get_imported_path(file : String) -> String:
	return _imported_paths.get(file, file)


## Keeps the path of the file, for something that finds it by that path which cannot be replaced
func keep(path : String) -> void:
	if _files.has(path):
		_kept[path] = true


## The path, written where it cannot be replaced, which finds the file of that path, or the files whose
## path begins with it, as in "res://levels/" + name. A uid stands for the path of its file
func keep_named(where : String, line : int, path : String, quiet : bool = false) -> void:
	if path.begins_with("uid://"):
		var id : int = ResourceUID.text_to_id(path)
		path = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else ""
	# The file something was imported to stands for what was imported
	var by_import : bool = _imported_sources.has(path)
	if by_import:
		path = _imported_sources[path]
	if _files.has(path):
		if !_kept.has(path) and !quiet:
			_named.append([where, line, path, by_import])
		_kept[path] = true
	elif path:
		keep_built(where, line, path)


## The beginning of paths that are built, as in "res://levels/" + name or "res://levels/%d.tscn", which keeps
## the path of every file whose path begins with it. Too short a beginning, as "res://" alone, is let go
func keep_built(where : String, line : int, path : String) -> void:
	for mark in ["%", "{", "*"]:
		if path.contains(mark):
			path = path.substr(0, path.find(mark))
	if path.length() <= "res://".length() or !path.begins_with("res://") or _built.has(path):
		return
	_built[path] = [where, line]


## A string that is the name of a file, as "icon.png", or the end of its path, as "icons/icon.png", may be
## put together with the folder of another file, as in texture.resource_path.get_base_dir().path_join("icon.png"),
## which finds it only as long as both keep their paths: every file of the folder of such a file keeps its
## path. Takes the files as they are when it is first called
func keep_by_name(where : String, line : int, text : String) -> void:
	if _names.is_empty():
		for path : String in _files:
			if !_names.has(path.get_file()):
				_names[path.get_file()] = PackedStringArray()
			_names[path.get_file()].append(path)
	if !_names.has(text.get_file()):
		return
	for path : String in _names[text.get_file()]:
		if path.ends_with("/" + text.trim_prefix("./").trim_prefix("/")) and !_folders.has(path.get_base_dir()):
			_folders[path.get_base_dir()] = [where, line, text]


## Keeps the paths that the text names, as a data file does
func keep_named_in(where : String, text : String, quiet : bool = false) -> void:
	for found in c_unquoted.search_all(text):
		var at : int = found.get_start()
		keep_named(where, text.count("\n", 0, at) if at > 0 else 0, found.get_string(), quiet)


## Decides on the new paths. Takes a seed and a prefix for the names, and the folders a file has to stay
## in, as those the warnings of scripts go by: a file in one of them, or in a folder in it, gets a path in
## that folder, and any other one a path in res://
func assign(seed : int, prefix : String, folders : PackedStringArray = []) -> void:
	for beginning : String in _built:
		for path : String in _files:
			if path.begins_with(beginning):
				_kept[path] = true
	for path : String in _files:
		if _folders.has(path.get_base_dir()):
			_kept[path] = true

	var taken : Dictionary
	for path : String in _files:
		taken[path.to_lower()] = true
	var paths : PackedStringArray = _files.keys()
	paths.sort()
	for path in paths:
		if _kept.has(path):
			continue
		var folder : String = "res:/"
		for kept_in : String in folders:
			if path.begins_with(kept_in + "/") and kept_in.length() > folder.length():
				folder = kept_in
		var random := RandomNumberGenerator.new()
		random.seed = hash(path) + seed
		var new_path : String
		while !new_path or taken.has(new_path.to_lower()):
			var name : String = prefix
			for i in NAME_LENGTH:
				name += CHARACTERS[random.randi() % CHARACTERS.length()]
			new_path = folder + "/" + name + "." + path.get_extension()
		# The files it was imported to stay in their folder, and keep what tells the kind of file
		var new_files : Dictionary # By the file it was imported to
		for file : String in _imported.get(path, []):
			random.seed = hash(file) + seed
			var new_file : String
			while !new_file or taken.has(new_file.to_lower()) or new_files.values().has(new_file):
				var name : String = prefix
				for i in NAME_LENGTH:
					name += CHARACTERS[random.randi() % CHARACTERS.length()]
				new_file = file.get_base_dir().path_join(name + "." + file.get_extension())
			new_files[file] = new_file

		# A pack is encrypted by the paths its files are written under: one that a filter would no longer go
		# for under its new path, or would only go for then, keeps the one it has
		var changes : bool = _is_encrypted(path + ".import") != _is_encrypted(new_path + ".import") if _imported.has(path) else _is_encrypted(path) != _is_encrypted(new_path)
		for file : String in new_files:
			changes = changes or _is_encrypted(file) != _is_encrypted(new_files[file])
		if changes:
			_kept[path] = true
			_kept_encrypted.append(path)
			continue

		taken[new_path.to_lower()] = true
		_paths[path] = new_path
		_sources[new_path] = path
		for file : String in new_files:
			taken[new_files[file].to_lower()] = true
			_imported_paths[file] = new_files[file]


## The filters by which the pack is encrypted, as the export preset has them, each a list of patterns:
## a file is encrypted when one of the first matches its path and none of the second does. Without them,
## nothing is encrypted
func set_encryption_filters(include : PackedStringArray, exclude : PackedStringArray) -> void:
	_encryption_filters = [include, exclude]


# Whether the pack has the file of that path encrypted, the way Godot decides on it
func _is_encrypted(path : String) -> bool:
	if _encryption_filters.is_empty():
		return false
	var encrypted : bool = false
	for i in 2:
		for filter : String in _encryption_filters[i]:
			filter = filter.strip_edges()
			if !filter.is_empty() and (path.matchn(filter) or path.trim_prefix("res://").matchn(filter)):
				encrypted = i == 0
	return encrypted


## What the export prints about the files that keep their paths
func get_messages() -> PackedStringArray:
	var messages : PackedStringArray
	if _kept_encrypted.size() == 1:
		messages.append("GDMaim - \"%s\" keeps its path, which the encryption filters of the export preset go by." % _kept_encrypted[0])
	elif _kept_encrypted.size() > 1:
		var more : String = "1 more file" if _kept_encrypted.size() == 2 else "%d more files" % (_kept_encrypted.size() - 1)
		messages.append("GDMaim - \"%s\" and %s keep their paths, which the encryption filters of the export preset go by." % [_kept_encrypted[0], more])
	for named in _named:
		var names : String = "the file it was imported to" if named[3] else "it"
		messages.append("GDMaim - %s:%d: \"%s\" keeps its path, as this names %s." % [named[0], named[1] + 1, named[2], names])
	for beginning : String in _built:
		var count : int = 0
		for path : String in _files:
			if path.begins_with(beginning):
				count += 1
		if count == 0:
			continue
		var files : String = "of a file, which keeps its path" if count == 1 else "of %d files, which keep their paths" % count
		messages.append("GDMaim - %s:%d: \"%s\" may begin the path %s." % [_built[beginning][0], _built[beginning][1] + 1, beginning, files])
	for folder : String in _folders:
		var count : int = 0
		for path : String in _files:
			if path.get_base_dir() == folder:
				count += 1
		var files : String = "whose file keeps its path" if count == 1 else "whose %d files keep their paths" % count
		messages.append("GDMaim - %s:%d: \"%s\" is the name of a file of %s, %s." % [_folders[folder][0], _folders[folder][1] + 1, _folders[folder][2], folder, files])
	return messages


## The path the file gets, which is its own if it keeps it
func get_path(path : String) -> String:
	return _paths.get(path, path)


## The path of the source of the file that got the given one, which is the same if it kept it
func get_source(path : String) -> String:
	return _sources.get(path, path)


## The new path of each file that got one, by its path
func get_paths() -> Dictionary:
	return _paths


## The path of each file that got another, by its new path
func get_sources() -> Dictionary:
	return _sources


## The text of a scene or a resource with the new paths in place of the old ones, where they are quoted
func rename_in(text : String) -> String:
	if _paths.is_empty():
		return text
	var parts : PackedStringArray
	var at : int = 0
	for found in c_quoted.search_all(text):
		var path : String = found.get_string(1)
		if !_paths.has(path):
			continue
		parts.append(text.substr(at, found.get_start(1) - at))
		parts.append(_paths[path])
		at = found.get_end(1)
	parts.append(text.substr(at))
	text = "".join(parts)

	# A uid next to a new path would lead to the old one: since Godot 4.7, the uid cache of an export holds the
	# paths of the source. Without it, the path is what the file is found by
	var lines : PackedStringArray = text.split("\n")
	for i in lines.size():
		if lines[i].begins_with("[ext_resource") and lines[i].contains(" uid=\"uid://"):
			var path : String = lines[i].get_slice(" path=\"", 1).get_slice("\"", 0)
			if _sources.has(path):
				lines[i] = c_uid_attribute.sub(lines[i], "")
	return "\n".join(lines)


## The uid cache of Godot with the new paths. Holds the number of uids, then each uid with its path
func rename_uid_cache(data : PackedByteArray) -> PackedByteArray:
	if data.size() < 4:
		return data
	var out := StreamPeerBuffer.new()
	var input := StreamPeerBuffer.new()
	input.data_array = data
	var count : int = input.get_u32()
	out.put_u32(count)
	for i in count:
		if input.get_position() + 12 > data.size():
			return data
		var id : int = input.get_u64()
		var size : int = input.get_u32()
		if input.get_position() + size > data.size():
			return data
		var path : String = input.get_data(size)[1].get_string_from_utf8()
		var bytes : PackedByteArray = get_path(path).to_utf8_buffer()
		out.put_u64(id)
		out.put_u32(bytes.size())
		out.put_data(bytes)
	return out.data_array
