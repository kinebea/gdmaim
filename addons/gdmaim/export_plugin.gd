extends EditorExportPlugin


const _Settings := preload("settings.gd")
const _Logger := preload("logger.gd")
const _GodotFiles := preload("godot_files.gd")
const _ScriptObfuscator := preload("obfuscator/script/script_obfuscator.gd")
const _Inliner := preload("obfuscator/script/inliner.gd")
const _PreprocessorHints := preload("obfuscator/script/preprocessor_hints.gd")
const _ResourceObfuscator := preload("obfuscator/resource/resource_obfuscator.gd")
const _SymbolTable := preload("obfuscator/symbol_table.gd")
const _Tokenizer := preload("obfuscator/script/tokenizer/tokenizer.gd")
const _Token := preload("obfuscator/script/tokenizer/token.gd")
const _Binash = preload("util/binash.gd")
const _FileRenamer := preload("obfuscator/file_renamer.gd")

const SOURCE_MAP_EXT : String = ".gd.map"
const GODOT_CLASS_CACHE_FILE : String = "global_script_class_cache.cfg"
const GODOT_EXTENSION_LIST_FILE : String = "extension_list.cfg"
# The sections of the project settings that only the editor goes by: the colors of folders, the plugins, the
# warnings of scripts, how the editor runs and exports the project
const EDITOR_SETTINGS : PackedStringArray = ["file_customization", "editor", "editor_plugins", "debug"]

var settings : _Settings

var _enabled : bool
var _features : PackedStringArray
var _convert_text_resources_to_binary : bool
var _export_path : String
var _source_map_filename : String
var _scripts_last_modification : Dictionary
var _autoloads : Dictionary
var _class_symbols : Dictionary
var _symbols : _SymbolTable
var _src_obfuscators : Dictionary
var _res_obfuscators : Dictionary
var _inject_autoload : String
var _exported_script_count : int
var _rgx : RegEx
var _godot_files : _GodotFiles
var _compiler
var _compress_mode : int
var _binash : _Binash
var _renamer : _FileRenamer # Of the files that get other paths, null when none do

#region addon_path
static var _addon_path : String = "res://addons/gdmaim/"

func _get_addon_path() -> String:
	var script : Script = get_script()
	if !script:
		return _addon_path
		
	var new_path : String = script.resource_path
	if new_path.is_empty():
		return _addon_path
		
	return new_path.get_base_dir().path_join("")
#endregion

func _get_name() -> String:
	return "gdmaim"

# A file Godot keeps for the project, in ".godot", or in "godot" for a project that does not hide that folder
static func _godot_data_path(file : String) -> String:
	var hidden : bool = ProjectSettings.get_setting("application/config/use_hidden_project_data_directory", true)
	return "res://" + (".godot" if hidden else "godot") + "/" + file

func _initialize_third_party() -> void:
	#GDShedor
	if Engine.has_singleton(&"GDShedor"):
		for _settings in Engine.get_main_loop().get_nodes_in_group(&"GDShedor"):
			_settings.call(&"disable_export_check", true)

func _export_begin(features : PackedStringArray, is_debug : bool, path : String, flags : int) -> void:
	_features = features
	_export_path = path
	_source_map_filename = _export_path.get_file().get_basename() + Time.get_datetime_string_from_system().replace(":", ".") + ".gd.map"
	_exported_script_count = 0
	
	if !is_instance_valid(settings):
		push_error("Not settings defined!\nObfuscation not executed for [{0}]".format([_export_path]))
		return
		
	settings.initialize_settings(true)
	# Turning off obfuscation only keeps names as they are, everything else still takes place
	_enabled = !features.has("no_gdmaim")
	_addon_path = _get_addon_path()
	
	_initialize_third_party()
	
	# The addon is not part of the game however it gets exported, so the extension it brings
	# along must not be in the list of extensions the game loads when it starts
	_godot_files = _GodotFiles.new()
	var extension_list_path : String = _godot_data_path(GODOT_EXTENSION_LIST_FILE)
	var extension_list_src := FileAccess.get_file_as_string(extension_list_path)
	var extension_list : String
	for line in extension_list_src.split("\n", false):
		if not line.ends_with("gdbc.gdextension"):
			extension_list += line + "\n"
	_godot_files.edit(extension_list_path, extension_list_src.to_utf8_buffer(), extension_list.to_utf8_buffer())
	
	if !_enabled:
		_godot_files.flush()
		return

	# Godot turns scripts into binary tokens before this plugin gets to see them, which
	# would leave the original scripts next to renamed scenes, resources and class names
	if get_export_preset().get_script_export_mode() != EditorExportPreset.MODE_SCRIPT_TEXT:
		_enabled = false
		_godot_files.flush()
		# Shown in the export dialog and printed as an error
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "GDMaim", 'Nothing has been obfuscated! The export preset has to export scripts as text: set "GDScript Export Mode" to "Text" in the "Scripts" tab of the export preset. To export binary tokens, use the "Export Mode" setting of GDMaim instead.')
		return

	# Get current addon folder
	_addon_path = _get_addon_path()
	
	_validate_settings()
	_convert_text_resources_to_binary = ProjectSettings.get_setting("editor/export/convert_text_resources_to_binary", false)
	if settings.symbol_seed == 0 and !settings.symbol_dynamic_seed:
		push_warning("GDMaim - The ID generation seed is still set to the default value of 0. Please choose another one.")
	
	var scripts : PackedStringArray = _get_files("res://", ".gd")
	
	_autoloads.clear()
	_src_obfuscators.clear()
	_res_obfuscators.clear()
	
	_symbols = _SymbolTable.new(settings)

	_binash = _Binash.new(path)
	
	# Gather autoloads, which the obfuscator needs to know regardless of any setting
	_inject_autoload = ""
	var cfg : ConfigFile = ConfigFile.new()
	cfg.load("res://project.godot")
	for autoload : String in (cfg.get_section_keys("autoload") if cfg.has_section("autoload") else []):
		var autoload_path : String = cfg.get_value("autoload", autoload)
		var is_singleton : bool = autoload_path.begins_with("*")
		autoload_path = autoload_path.replace("*", "")
		if autoload_path.begins_with("uid://"):
			autoload_path = ResourceUID.uid_to_path(autoload_path)
		_autoloads[autoload_path] = autoload
		if settings.source_map_inject_name and !_inject_autoload and is_singleton and autoload_path.ends_with(".gd"):
			_inject_autoload = autoload_path
		_symbols.lock_symbol_name(autoload)
		if is_singleton:
			_symbols.add_autoload(autoload)
	if settings.source_map_inject_name and !_inject_autoload:
		push_warning("GDMaim - No valid autoload found! GDMaim will not be able to print the source map filename to the console on the exported build.")
	
	# Gather built-in variant and global symbols
	var builtins : Script = preload("builtins.gd")
	for global in builtins.GLOBALS:
		_symbols.lock_symbol_name(global)
	# A script may declare one with the same name, which every other script still reads as the global one
	for constant_ in builtins.GLOBAL_CONSTANTS:
		_symbols.lock_symbol_name(constant_)
	for key in builtins.DICTIONARY_KEYS:
		_symbols.lock_symbol_name(key)
	for variant in builtins.VARIANTS:
		if variant.has("class"):
			_symbols.lock_symbol_name(variant["class"])
		for signal_ in variant.get("signals", []):
			_symbols.lock_symbol_name(signal_)
		for constant_ in variant.get("constants", []):
			_symbols.lock_symbol_name(constant_)
		for var_ in variant.get("properties", []):
			_symbols.lock_symbol_name(var_)
		for func_ in variant.get("methods", []):
			_symbols.lock_symbol_name(func_)
			
	settings.custom_token_regex_buffer.clear()
	if settings.use_custom_token_ignore_file:
		var file : String = settings.custom_token_ignore_file_path
		if FileAccess.file_exists(file):
			var packed : PackedStringArray = FileAccess.get_file_as_string(file).split("\n") 
			
			if settings.use_custom_token_as_regex:				
				for smb in packed:
					smb = smb.strip_edges()
					if smb.is_empty() or smb.begins_with("#"):
						continue
						
					var rgx : RegEx = RegEx.create_from_string(smb, false)
					
					if rgx.is_valid():
						settings.custom_token_regex_buffer.append(rgx)
					else:
						printerr("An invalid regex sentence of {0} in custom token file".format([smb]))
			else:			
				for smb in packed:
					smb = smb.strip_edges()
					if smb.is_empty() or smb.begins_with("#"):
						continue
					_symbols.lock_symbol_name(smb)
	
	# Gather built-in class symbols
	for class_ in ClassDB.get_class_list():
		for symbol in _get_class_symbols(class_):
			_symbols.lock_symbol_name(symbol)
	
	# Parse scripts and gather their symbols, skipping those the preset never exports
	var excluded : PackedStringArray = get_export_preset().get_exclude_filter().split(",", false)
	for paths in [scripts, _get_files("res://", ".tscn"), _get_files("res://", ".scn"), _get_files("res://", ".tres")]:
		for script_path in paths:
			if !_is_excluded(script_path, excluded):
				_parse_script(script_path)
	
	# GDShedor
	if Engine.has_singleton(&"GDShedor"):
		for _settings in Engine.get_main_loop().get_nodes_in_group(&"GDShedor"):
			var packed : PackedStringArray = _settings.call(&"get_custom_locked")
			var data : Dictionary = _settings.call(&"get_custom_names")
			
			for smb in packed:
				smb = smb.strip_edges()
				if smb.is_empty() or smb.begins_with("#"):
					continue
					
				_symbols.lock_symbol_name(smb)
				
			for k : StringName in data.keys():
				var symb : _SymbolTable._Symbol = _symbols.create_global_symbol(k)
				var key : StringName = data[k]
				_symbols.lock_symbol_name(key)
				
				_symbols.rename_symbol(symb, key)
				
				
	_symbols.resolve_symbol_paths()
	# Before the names change, for the warnings of each script
	for obfuscator : _ScriptObfuscator in _src_obfuscators.values():
		obfuscator.collect_name_parameters()
		obfuscator.collect_dictionary_keys()
	_collect_json_keys()

	#if settings.obfuscation_enabled: #settings.obfuscation_enabled # Discrepancy with the objective of this variable in the setting.
		# JUMP 127
	if settings.obfuscation_enabled:
		_symbols.obfuscate_symbols()
		if settings.keep_warned_names:
			_keep_warned_names()
		_warn_keys_read_as_members()
	_renamer = null
	# Resources left as they are would still name the files by their old paths
	if settings.obfuscation_enabled and settings.rename_files and !settings.exclude_resources:
		_rename_files()

	var named_enums : bool = true
	# A key of an enum turns into a whole number, which such a project does not take where the enum is expected
	if settings.obfuscation_enabled and settings.inline_enums and ProjectSettings.get_setting("debug/gdscript/warnings/enable", true) and int(ProjectSettings.get_setting("debug/gdscript/warnings/int_as_enum_without_cast", 1)) == 2:
		named_enums = false
		push_warning("GDMaim - Inline Enums leaves the keys of enums with a name as they are, as the warning 'Int As Enum Without Cast' is set to Error in the project settings.")
	if settings.obfuscation_enabled and (settings.inline_constants or settings.inline_enums):
		_Inliner.new().run(_src_obfuscators.values(), _symbols, settings.inline_constants, settings.inline_enums, named_enums)
	
	# Initialize gdbc if necessary
	_compiler = null
	if settings.export_mode != settings._ExportMode.TEXT and ClassDB.class_exists("BytecodeCompiler"):
		_compiler = ClassDB.instantiate("BytecodeCompiler")
		if settings.export_mode == settings._ExportMode.BINARY:
			print("GDMaim - Exporting scripts as binary tokens.")
			_compress_mode = _compiler.UNCOMPRESSED
		else:
			print("GDMaim - Exporting scripts as compressed binary tokens.")
			_compress_mode = _compiler.COMPRESSED
	else:
		if settings.export_mode != settings._ExportMode.TEXT and !ClassDB.class_exists("BytecodeCompiler"):
			printerr("GDMaim - Failed to locate GDBC! Cannot compile scripts to bytecode!")
		print("GDMaim - Exporting scripts as plain text.")
	
	# Modify class cache
	var class_cache := ConfigFile.new()
	var class_cache_path : String = _godot_data_path(GODOT_CLASS_CACHE_FILE)
	var class_cache_src : PackedByteArray = FileAccess.get_file_as_bytes(class_cache_path)
	class_cache.parse(class_cache_src.get_string_from_utf8())
	var classes : Array[Dictionary] = []
	classes.assign(class_cache.get_value("", "list"))
	for class_data : Dictionary in classes:
		if _class_symbols.has(class_data.class):
			class_data.class = StringName(_class_symbols[class_data.class].get_name())
		if _class_symbols.has(class_data.base):
			class_data.base = StringName(_class_symbols[class_data.base].get_name())
		if _renamer:
			class_data.path = _renamer.get_path(class_data.path)
	class_cache.set_value("", "list", classes)
	_godot_files.edit(class_cache_path, class_cache_src, class_cache.encode_to_text().to_utf8_buffer())

	# The uids lead to the files where they now are
	var uid_cache_path : String = _godot_data_path("uid_cache.bin")
	if _renamer and FileAccess.file_exists(uid_cache_path):
		var uid_cache_src : PackedByteArray = FileAccess.get_file_as_bytes(uid_cache_path)
		_godot_files.edit(uid_cache_path, uid_cache_src, _renamer.rename_uid_cache(uid_cache_src))

	# Apply changes made to Godot's internal export files
	_godot_files.flush()
	
func _export_end() -> void:
	# The libraries of the addon are of no use to the game, however it got exported. They are
	# next to it by now. The second attempt is for an export that would only copy them later,
	# which an export from the command line does not get to, as the editor quits right away
	if !_export_path.is_empty():
		_clean_libs(_export_path)
		Engine.get_main_loop().create_timer(3.0).timeout.connect(_clean_libs.bind(_export_path))

	# Revert temporary changes made to Godot files
	if _godot_files:
		_godot_files.restore()
		_godot_files = null
	
	if !_enabled:
		return
	
	if _exported_script_count == 0:
		push_error('GDMaim - No scripts have been exported! Please set the export mode of scripts to "Text" in the current export template.')
	else:
		_save_source_map()
		if settings.verify_scripts:
			_verify_scripts()

	_autoloads.clear()
	_symbols = null
	_src_obfuscators.clear()
	_res_obfuscators.clear()
	_Logger.clear_all()
	_binash = null
	_renamer = null

	if is_instance_valid(settings):
		settings.custom_token_regex_buffer.clear()




func _save_source_map() -> void:
	_write_file_str(get_script().resource_path.get_base_dir() + "/.gitignore", "cache/\nsource_maps/\nbackup/")
	
	_build_data_path(settings.source_map_path)
	var files : PackedStringArray
	for filepath in DirAccess.get_files_at(settings.source_map_path):
		if filepath.begins_with(_export_path.get_file().get_basename()) and filepath.length() == _source_map_filename.length():
			files.append(filepath)
	files.sort()
	files.reverse()
	for i in range(files.size() - 1, maxi(-1, settings.source_map_max_files - 2), -1):
		DirAccess.remove_absolute(settings.source_map_path + "/" + files[i])
	
	var source_map : Dictionary = {
		"version": "2.0",
		"symbols": { "source": {}, "export": {}, },
		"scripts": {},
		"resources": {},
		# The path each file got, by its path in the source, for those that got another
		"files": _renamer.get_paths() if _renamer else {},
	}
	for symbol : _SymbolTable._Symbol in _symbols._global_symbols.values() + _symbols._local_symbols:
		source_map["symbols"]["source"][symbol.get_source_name()] = symbol.get_name()
		source_map["symbols"]["export"][symbol.get_name()] = symbol.get_source_name()
	for path in _src_obfuscators:
		var obfuscator : _ScriptObfuscator = _src_obfuscators[path]
		var mappings : Array[Dictionary] = obfuscator.generate_line_mappings()
		var data : Dictionary = {
			"source_code": obfuscator.source_code,
			"export_code": obfuscator.generated_code,
			"source_mappings": mappings[0],
			"export_mappings": mappings[1],
			"log": _Logger.get_log(obfuscator),
		}
		source_map["scripts"][obfuscator.path] = data
	for path in _res_obfuscators:
		var obfuscator : _ResourceObfuscator = _res_obfuscators[path]
		var data : Dictionary = {
			"source_code": obfuscator.get_source_data(),
			"export_code": obfuscator.get_data(),
			"log": _Logger.get_log(obfuscator),
		}
		source_map["resources"][obfuscator.path] = data
	var full_source_map_path : String = settings.source_map_path + "/" + _source_map_filename
	var file := FileAccess.open(full_source_map_path, FileAccess.WRITE)
	if file:
		var data : PackedByteArray = JSON.stringify(source_map, "\t").to_utf8_buffer()
		if settings.source_map_compress:
			file.store_8(FileAccess.COMPRESSION_GZIP)
			file.store_64(data.size())
			file.store_buffer(data.compress(FileAccess.COMPRESSION_GZIP))
		else:
			file.store_8(255)
			file.store_buffer(data)
		file.close()
		print("GDMaim - A source map has been saved to '" + full_source_map_path + "'")
	else:
		push_warning("GDMaim - Failed to write source map to '" + full_source_map_path + "'!")


# Has another Godot load every script of the pack that got exported, and reports the ones that
# do not compile. Godot names the exported script, its line and its names: the report leads
# them back to the source. A script that only fails for needing one of those is counted, not reported
func _verify_scripts() -> void:
	var pack : String = _get_exported_pack()
	if pack.is_empty():
		print("GDMaim - The exported scripts have not been checked: there is no pack file at '" + _export_path + "'")
		return
	
	var checker : String = ProjectSettings.globalize_path(_get_addon_path() + "util/check_pack.gd")
	var output : Array = []
	# Run in an empty folder: Godot finds what is not in the pack in the folder it runs in, which would have
	# the scripts of the project that are not exported checked as well, as they are before they are renamed
	var empty : String = OS.get_user_data_dir().path_join("gdmaim_check")
	DirAccess.make_dir_recursive_absolute(empty)
	OS.execute(OS.get_executable_path(), ["--headless", "--path", empty, "--main-pack", pack, "--script", checker], output, true)
	var lines : PackedStringArray = "\n".join(output).replace("\r", "").split("\n")
	
	var source_names : Dictionary
	for symbol : _SymbolTable._Symbol in _symbols._global_symbols.values() + _symbols._local_symbols:
		source_names[symbol.get_name()] = symbol.get_source_name()
	
	const CHECKED : String = "GDMaim - Scripts checked: "
	var where := RegEx.create_from_string("at: GDScript::reload \\((.+):(\\d+)\\)")
	var needs := RegEx.create_from_string("\"(res://[^\"]+)\"")
	var checked : int = -1
	var errors : Array[Dictionary] = []
	var with_errors : Dictionary
	for i in lines.size():
		if lines[i].begins_with(CHECKED):
			checked = lines[i].trim_prefix(CHECKED).to_int()
		if !lines[i].begins_with("SCRIPT ERROR: ") or i + 1 == lines.size():
			continue
		var found : RegExMatch = where.search(lines[i + 1])
		if !found:
			continue
		var message : String = lines[i].trim_prefix("SCRIPT ERROR: ").trim_prefix("Parse Error: ").trim_prefix("Compile Error: ")
		# The paths of the source, for files that got other ones
		var path : String = _renamer.get_source(found.get_string(1)) if _renamer else found.get_string(1)
		if _renamer:
			for renamed : String in _renamer.get_paths().values():
				message = message.replace(renamed, _renamer.get_source(renamed))
		errors.append({ "path": path, "line": found.get_string(2).to_int(), "message": message })
		with_errors[path] = true
	
	# A script may only fail for needing one that does not compile, which is nothing to look into
	var failed : Dictionary
	var held_up : Dictionary
	var reports : PackedStringArray = []
	for error in errors:
		var needed : RegExMatch = needs.search(error.message)
		if error.message.begins_with("Failed to compile depended scripts") or (needed and needed.get_string(1) != error.path and with_errors.has(needed.get_string(1))):
			held_up[error.path] = true
			continue
		var line : int = error.line
		if _src_obfuscators.has(error.path):
			# Lines count from zero in the mappings
			line = _src_obfuscators[error.path].generate_line_mappings()[1].get(line - 1, line - 1) + 1
		var report : String = error.path + ":" + str(line) + " does not compile once exported: " + _to_source_names(error.message, source_names)
		failed[error.path] = true
		if !reports.has(report):
			reports.append(report)
	for path in failed:
		held_up.erase(path)
	if failed.is_empty():
		# What they need is not among the scripts that got checked
		for path in held_up:
			failed[path] = true
			reports.append(path + " does not compile once exported: a script it needs does not compile")
		held_up.clear()
	for report in reports:
		push_error("GDMaim - " + report)
	
	if checked == -1:
		push_warning("GDMaim - The exported scripts could not be checked: Godot did not get to load them from '" + pack + "'")
	elif failed.is_empty():
		print("GDMaim - All " + str(checked) + " exported scripts compile")
	else:
		var summary : String = str(failed.size()) + " of " + str(checked) + " exported scripts " + ("does" if failed.size() == 1 else "do") + " not compile"
		if !held_up.is_empty():
			summary += ", which keeps " + str(held_up.size()) + " more from compiling"
		push_error("GDMaim - " + summary)


# The pack file of the export, or nothing for an export which has none of its own
func _get_exported_pack() -> String:
	var path : String = _export_path
	if path.is_relative_path():
		path = "res://".path_join(path)
	path = ProjectSettings.globalize_path(path)
	if !(path.get_extension() in ["pck", "zip"]):
		path = path.get_basename() + ".pck"
	return path if FileAccess.file_exists(path) else ""


# Puts the names of the source in place of the generated ones Godot quotes in a message
func _to_source_names(message : String, source_names : Dictionary) -> String:
	var parts : PackedStringArray = message.split("\"")
	for i in range(1, parts.size(), 2):
		var name : String = parts[i].trim_suffix("()")
		if source_names.has(name):
			parts[i] = parts[i].replace(name, source_names[name])
	return "\"".join(parts)



func _clean_libs(target_path : String) -> void:
	if target_path.is_empty():
		return
		
	const LIBS_NAME : PackedStringArray = ["libgdbc", "gdbc", "gdshedor"]
	const EXTENSION : PackedStringArray = ["dll", "a", "wasm", "dylib", "so"]
		
	var sweet_msg : bool = true
	var dir : String = target_path.get_base_dir()
	
	if DirAccess.dir_exists_absolute(dir):
		var da : DirAccess = DirAccess.open(dir)
		if da:
			da.list_dir_begin()
			var file_name : String = da.get_next()
			var queue : PackedStringArray = []
			
			while file_name != "":
				if !da.current_is_dir():
					var _file_name : String = file_name.to_lower()
					var vstart : String = _file_name.get_slice(".", 0)
					var vend : String = _file_name.get_extension()
					
					if vstart in LIBS_NAME and vend in EXTENSION:
						queue.append(file_name)
						
				file_name = da.get_next()
			
			var msg : String = ""
			for q : String in queue:
				var target : String = dir.path_join(q)
				DirAccess.remove_absolute(target)
				
				if sweet_msg:
					msg += "\n\t{0}".format([target])
			
			if sweet_msg and !msg.is_empty():
				print("[GDMaim] internal lib file/s cleaned",msg)


func _export_file(path : String, type : String, features : PackedStringArray) -> void:
	# The addon is never part of the game, also if the preset does not exclude it
	if path.begins_with(_addon_path):
		skip()
		return

	if !_enabled:
		return

	var ext : String = path.get_extension()
	# The path it is exported under, which Rename Files may have changed
	var target : String = _renamer.get_path(path) if _renamer else path
	if _renamer and _renamer.is_renamed_import(path):
		_export_imported(path, target, features)
	elif ext == "ico":
		skip() #HACK
		add_file(path, FileAccess.get_file_as_bytes(path), true) #HACK
	elif ext == "tres" or ext == "tscn":
		# Always, as even without export vars a resource may refer to renamed methods and properties
		var data : String = _obfuscate_resource(path, FileAccess.get_file_as_string(path))

		skip()

		if settings.export_mode != settings._ExportMode.TEXT:
			var bytes : PackedByteArray = _binash.get_bytes_from_text(data, ext, settings.export_mode == settings._ExportMode.COMPRESSED, path)

			if bytes.size() > 0:
				if target == path:
					add_file(path.trim_suffix(ext) + ext.trim_prefix("t"), bytes, true)
				else:
					_add_remapped_file(target, target.trim_suffix(ext) + ext.trim_prefix("t"), bytes)
				return

			printerr("[GDMaim] convertion error for: ", path)

		add_file(target, data.to_utf8_buffer(), false)

	elif ext == "res" or ext == "scn":
		if settings.obfuscate_export_vars or ext == "scn" or _src_obfuscators.has(str(path,":",0)):
			var data : String = _binash.get_text(path)
			
			if !data.is_empty():
				var source_data : String = data
				data = _obfuscate_resource(path, data)
				if data.strip_edges() == source_data.strip_edges():
					# Nothing in it got renamed, so the file is exported the way it is
					_res_obfuscators.erase(path)
					return
				skip()
				
				if settings.export_mode != settings._ExportMode.TEXT:
					
					var bytes : PackedByteArray = _binash.get_bytes_from_text(data, "t" + ext, settings.export_mode == settings._ExportMode.COMPRESSED, path)
					
					if bytes.size() > 0:
						add_file(path, bytes, false)
						return
						
					printerr("[GDMaim] convertion error file: ", path)
					
				add_file(path.trim_suffix(ext) + "t" + ext, data.to_utf8_buffer(), true)
				return
				
			printerr("[GDMaim] error on read file: ", path)
				
	elif ext == "gd":
		var code : String = _obfuscate_script(path)
		skip()
		if !_compiler:
			add_file(target, code.to_utf8_buffer(), false)
		elif target == path:
			add_file(path + "c", _compiler.compile_from_string(code, _compress_mode), true) # convert .gd to .gdc
		else:
			_add_remapped_file(target, target + "c", _compiler.compile_from_string(code, _compress_mode))
		_exported_script_count += 1

	else:
		var data : String = strip(path)
		if data.is_empty():
			if target != path:
				skip()
				add_file(target, FileAccess.get_file_as_bytes(path), false)
			return
		skip()
		add_file(target, data.to_utf8_buffer(), false)


# Exports a file that Godot imports under the path it got, the way Godot does under its own: the files
# it was imported to, those of the features of the export alone, and what leads to them, which Godot
# looks for next to the path a file is loaded by
func _export_imported(path : String, target : String, features : PackedStringArray) -> void:
	var config := ConfigFile.new()
	if config.load(path + ".import") != OK:
		return
	skip()
	for key in config.get_section_keys("remap"):
		if key != "path" and !key.begins_with("path."):
			continue
		if key != "path" and !features.has(key.get_slice(".", 1)):
			config.erase_section_key("remap", key)
			continue
		var file : String = str(config.get_value("remap", key))
		add_file(_renamer.get_imported_path(file), FileAccess.get_file_as_bytes(file), false)
		config.set_value("remap", key, _renamer.get_imported_path(file))
	# What only the editor needs, which names the file by its path
	for section in ["deps", "params"]:
		if config.has_section(section):
			config.erase_section(section)
	add_file(target + ".import", config.encode_to_text().to_utf8_buffer(), false)


# Adds a file that gets another extension than the one it is loaded by, as a script turned into binary
# tokens, with a remap file at its path that leads to it, the way Godot does for a file it converts
func _add_remapped_file(path : String, file : String, bytes : PackedByteArray) -> void:
	add_file(file, bytes, false)
	add_file(path + ".remap", ("[remap]\n\npath=\"%s\"\n" % file).to_utf8_buffer(), false)


# Files the preset's exclude filter keeps out of the export, matched as Godot matches them.
static func _is_excluded(path : String, filters : PackedStringArray) -> bool:
	var relative : String = path.trim_prefix("res://")
	for filter in filters:
		filter = filter.strip_edges()
		if path.matchn(filter) or relative.matchn(filter):
			return true
	return false


func _get_class_symbols(class_ : String) -> PackedStringArray:
	const setget : PackedStringArray = ["set_", "get_"]
	var symbols : PackedStringArray
	
	symbols.append(class_)
	
	for signal_ in ClassDB.class_get_signal_list(class_, true):
		symbols.append(signal_.name)
	
	for const_ in ClassDB.class_get_integer_constant_list(class_, true):
		symbols.append(const_)
	
	for enum_ in ClassDB.class_get_enum_list(class_, true):
		symbols.append(enum_)
		for key_ in ClassDB.class_get_enum_constants(class_, enum_, true):
			symbols.append(key_)
	
	for var_ in ClassDB.class_get_property_list(class_, true):
		const EXCLUDE_USAGES : PackedInt32Array = [64]
		if !EXCLUDE_USAGES.has(var_.usage):
			symbols.append(var_.name)
	
	for func_ in ClassDB.class_get_method_list(class_, true):
		symbols.append(func_.name)
		
		for x : String in setget:
			var ns : String = func_.name.trim_prefix(x)
			if ns != func_.name:
				symbols.append(ns)
				break
	
	return symbols


func _parse_script(path : String) -> void:
	var source_code : String
	var as_embedded : bool = false
	if path.ends_with(".gd"):
		source_code = str(FileAccess.get_file_as_string(path).strip_edges(), "\n")
		
	elif path.ends_with(".tscn") or path.ends_with(".scn") or path.ends_with(".tres"):
		#SOURCE
		var source_codes : Array[String] = []
		var data : String = ""
		
		if null == _rgx:
			_rgx = RegEx.create_from_string('script\\/source\\s*=\\s*"((?:\\\\.|[^"\\\\])*)"')

		if path.ends_with(".scn"):
			data = _binash.get_text(path)
		else:
			data = FileAccess.get_file_as_string(path)

		if data.contains("script/source"):
			for r_match : RegExMatch in _rgx.search_all(data):
				source_codes.append(_unescape(r_match.get_string(1)))

		as_embedded = source_codes.size() > 0
		for x : int in range(source_codes.size()):
			var _source_code : String = source_codes[x]
			var embedded_path : String = str(path,":",x)
			var obfuscator := _ScriptObfuscator.new(embedded_path)
			_src_obfuscators[embedded_path] = obfuscator
			_source_code = str(_source_code.strip_edges(), "\n")


			_Logger.swap(obfuscator)
			_Logger.clear()
			_Logger.write("Export log for '" + embedded_path + "'\n")
			_Logger.write("---------- " + " Parsing script embedded " + embedded_path + " ----------")


			obfuscator.parse(_source_code, _symbols, _symbols.create_global_symbol(_autoloads[embedded_path]) if _autoloads.has(embedded_path) else null)
			obfuscator.check_exclusion_source(path, _source_code)

			_Logger.write("\nAbstract Syntax Tree\n" + obfuscator._ast.print_tree(-1))

			_Logger.write("\n---------- " + " Resolving symbols " + embedded_path + " ----------\n")
		return
			
	if source_code.is_empty():return
	var obfuscator := _ScriptObfuscator.new(path)
	_src_obfuscators[path] = obfuscator
	
	_Logger.swap(obfuscator)
	_Logger.clear()
	_Logger.write("Export log for '" + path + "'\n")
	_Logger.write("---------- " + " Parsing script " + path + " ----------")
	
	obfuscator.parse(source_code, _symbols, _symbols.create_global_symbol(_autoloads[path]) if _autoloads.has(path) else null)
	obfuscator.check_exclusion_source(path, source_code)
	
	if obfuscator.get_class_symbol():
		_class_symbols[obfuscator.get_class_symbol().to_string()] = obfuscator.get_class_symbol()
	
	_Logger.write("\nAbstract Syntax Tree\n" + obfuscator._ast.print_tree(-1))
	
	_Logger.write("\n---------- " + " Resolving symbols " + path + " ----------\n")


# A member read with a dot from something of no known type is renamed, which breaks the read when that is a
# dictionary. Warned about once by name, when some script writes the name as the key of a dictionary
# Takes note of the keys of the dictionaries in the JSON files of the project, which a script may read with
# a dot, as in catalog.data.key, after those written in the scripts
func _collect_json_keys() -> void:
	const MAX_SIZE : int = 1 << 20
	for path : String in _get_files("res://", ".json"):
		var file : FileAccess = FileAccess.open(path, FileAccess.READ)
		if !file or file.get_length() > MAX_SIZE:
			continue
		var text : String = file.get_as_text()
		var json : JSON = JSON.new()
		if json.parse(text) != OK:
			continue
		var keys : Dictionary
		_find_json_keys(json.data, keys)
		for key : String in keys:
			var at : int = text.find("\"" + key + "\"")
			_symbols.add_dictionary_key(key, path, text.count("\n", 0, at) if at > 0 else 0)


static func _find_json_keys(value : Variant, keys : Dictionary) -> void:
	if value is Dictionary:
		for key : Variant in value:
			keys[str(key)] = true
			_find_json_keys(value[key], keys)
	elif value is Array:
		for item : Variant in value:
			_find_json_keys(item, keys)


func _warn_keys_read_as_members() -> void:
	var reads : Dictionary # By name: [how many lines read it, the first path, its line]
	for obfuscator : _ScriptObfuscator in _src_obfuscators.values():
		for found in obfuscator.find_keys_read_as_members():
			if !reads.has(found[1]):
				reads[found[1]] = [0, obfuscator.path, found[0]]
			reads[found[1]][0] += 1
	var lock : String = _Settings.current.preprocessor_prefix + _PreprocessorHints.LOCK_SYMBOLS
	for name : String in reads:
		var read : Array = reads[name]
		var key : Array = _symbols.find_dictionary_key(name)
		var more : String = " and %d more lines" % (read[0] - 1) if read[0] > 2 else " and 1 more line" if read[0] == 2 else ""
		push_warning("GDMaim - %s:%d%s: .%s is read from something of no known type, so it is renamed like a member, though \"%s\" is the key of a dictionary at %s:%d. If that is a dictionary, declare it to be a Dictionary, read the key with [\"%s\"], or add %s where the member is declared to keep its name." % [read[1], read[2] + 1, more, name, name, key[0], key[1] + 1, name, lock])


func _obfuscate_script(path : String) -> String:
	var obfuscator : _ScriptObfuscator = _src_obfuscators[path]
	
	_Logger.swap(obfuscator)
	_Logger.write("\n---------- " + " Obfuscating script " + path + " ----------")
	
	obfuscator.run(_features)
	if _Settings.current.obfuscation_enabled:
		# A line may hold the same thing twice, which is warned about once
		var warned : Dictionary
		for found in _find_name_warnings(obfuscator):
			if !warned.has(found[2]):
				warned[found[2]] = true
				push_warning(found[2])

	# Inject startup code into the first autoload
	if path == _inject_autoload:
		_inject_source_map_name(obfuscator)

	return obfuscator.generate_source_code()


# What a script would no longer find once renamed, each as [line of source, the names that would keep it
# working by keeping their name, the warning]
func _find_name_warnings(obfuscator : _ScriptObfuscator) -> Array:
	var path : String = obfuscator.path
	var hint : String = _Settings.current.preprocessor_prefix + _PreprocessorHints.OBFUSCATE_STRINGS
	var lock : String = _Settings.current.preprocessor_prefix + _PreprocessorHints.LOCK_SYMBOLS
	var warnings : Array
	for found in obfuscator.find_unrenamed_names():
		if found[2]:
			# A hint on the line would rename the keys of the dictionary as well
			warnings.append([found[0], [found[1]], "GDMaim - %s:%d: \"%s\" is a name that gets renamed, but not in this string, which is given as the %s of a dictionary. Add %s where it is declared to keep its name." % [path, found[0] + 1, found[1], found[2], lock]])
		else:
			warnings.append([found[0], [found[1]], "GDMaim - %s:%d: \"%s\" is a name that gets renamed, but not in this string. Add %s to the line to have the string renamed as well." % [path, found[0] + 1, found[1], hint]])
	for found in obfuscator.find_names_given_to_name_parameters():
		var parameters : String = _Settings.current.preprocessor_prefix + _PreprocessorHints.OBFUSCATE_STRING_PARAMETERS + " " + found[3]
		var does : String = "gives to %s() as the name" if found[5] else "looks for among the names that %s() gives"
		warnings.append([found[0], [found[1]], "GDMaim - %s:%d: \"%s\" is a name that gets renamed, but not in this string, which %s() %s. Add %s ahead of that function to have the string renamed as well." % [path, found[0] + 1, found[1], found[2], does % found[4], parameters]])
	for found in obfuscator.find_names_lost_by_pattern():
		var names : PackedStringArray = found[4]
		var more : String = " and %d more" % (names.size() - 1) if names.size() > 1 else ""
		warnings.append([found[0], Array(names), "GDMaim - %s:%d: %s(\"%s\") picks among the names that %s() gives, which no longer has \"%s\"%s once renamed. Add %s where they are declared to keep their names." % [path, found[0] + 1, found[1], found[2], found[3], names[0], more, lock]])
	for found in obfuscator.find_names_given_by_variable():
		var names : PackedStringArray = found[4]
		if !found[1]:
			warnings.append([found[0], [found[2]], "GDMaim - %s:%d: \"%s\" is a name that gets renamed, but not in this string, which may be the name not written out that %s() in the same function is given. Add %s where it is declared to keep its name, or %s to the line to have the string renamed as well." % [path, found[0] + 1, found[2], found[3], lock, hint]])
			continue
		var more : String = " and %d more" % (names.size() - 1) if names.size() > 1 else ""
		var built : String = {"begins_with": "\"%s\" + ...", "ends_with": "... + \"%s\"", "contains": "... + \"%s\" + ..."}[found[1]] % found[2]
		var no_longer : String = {"begins_with": "begin with", "ends_with": "end with", "contains": "have"}[found[1]]
		if names.size() == 1:
			no_longer = {"begins_with": "begins with", "ends_with": "ends with", "contains": "has"}[found[1]]
		warnings.append([found[0], Array(names), "GDMaim - %s:%d: %s may build the name that %s() in the same function is given, but \"%s\"%s no longer %s \"%s\" once renamed. Add %s where they are declared to keep their names." % [path, found[0] + 1, built, found[3], names[0], more, no_longer, found[2], lock]])
	return warnings


# Gives back their names to the members that the scripts and scenes would no longer find once renamed,
# which would be warned about, before any file is exported with the names they were given. A name another
# member has been given stays renamed, and warned about.
func _keep_warned_names() -> void:
	var kept : Dictionary # By name: [path, line] of the first place that would no longer find it
	for obfuscator : _ScriptObfuscator in _src_obfuscators.values():
		# The strings that hints rename find what gets renamed, so they need no name kept
		obfuscator.rename_strings_ahead()
		for found in _find_name_warnings(obfuscator):
			for name : String in found[1]:
				if !kept.has(name):
					kept[name] = [obfuscator.path, found[0]]
		for found in obfuscator.find_keys_read_as_members():
			if !kept.has(found[1]):
				kept[found[1]] = [obfuscator.path, found[0]]
		obfuscator.undo_string_renames()
	# The values of scenes and resources saved as text; those in binary files stay warned about
	var excluded : PackedStringArray = get_export_preset().get_exclude_filter().split(",", false)
	var log : Variant = _Logger.current_log
	for path : String in _get_files("res://", ".tscn") + _get_files("res://", ".tres"):
		if _is_excluded(path, excluded):
			continue
		var obfuscator := _ResourceObfuscator.new(path)
		_Logger.swap(obfuscator)
		obfuscator.run(FileAccess.get_file_as_string(path), _symbols)
		for found in obfuscator.lost_names:
			if !kept.has(found[1]):
				kept[found[1]] = [path, found[0]]
		_Logger.logs.erase(obfuscator)
	_Logger.current_log = log
	for name : String in kept:
		if _symbols.keep_name(name):
			print("GDMaim - %s:%d: \"%s\" keeps its name, as this would no longer find it once renamed." % [kept[name][0], kept[name][1] + 1, name])


# Gives the scripts, scenes and resources saved as text other paths, see Rename Files, and puts them in
# place of the old ones in the strings of the scripts. Scenes and resources get theirs as they are exported.
func _rename_files() -> void:
	var excluded : PackedStringArray = get_export_preset().get_exclude_filter().split(",", false)
	var files : PackedStringArray
	for ext in _FileRenamer.RENAMED_EXTENSIONS:
		for path in _get_files("res://", "." + ext):
			if !path.begins_with(_addon_path) and !_is_excluded(path, excluded):
				files.append(path)
	_renamer = _FileRenamer.new(files)
	# A pack is encrypted by the paths of its files, which the filters of the preset are written for
	if get_export_preset().get_encrypt_pck():
		_renamer.set_encryption_filters(get_export_preset().get_encryption_in_filter().split(",", false), get_export_preset().get_encryption_ex_filter().split(",", false))

	# The files Godot imports, as images, sounds and models, with the files it imported them to
	var imported_types : Dictionary # What each one is imported as, by its path
	var import_settings : Dictionary # The settings of each import, by the path of its file, at the lines they are on
	for import_path in _get_files("res://", ".import"):
		var path : String = import_path.trim_suffix(".import")
		if path.begins_with(_addon_path) or _is_excluded(path, excluded) or !FileAccess.file_exists(path):
			continue
		var text : String = FileAccess.get_file_as_string(import_path)
		var params : int = text.find("[params]")
		if params >= 0:
			import_settings[import_path] = "\n".repeat(text.count("\n", 0, params)) + text.substr(params)
		var config := ConfigFile.new()
		if !settings.rename_imported_files or config.parse(text) != OK or !config.has_section("remap"):
			continue
		var imported_to : PackedStringArray
		for key in config.get_section_keys("remap"):
			if key == "path" or key.begins_with("path."):
				imported_to.append(str(config.get_value("remap", key)))
		# One that is kept as it is, or imported to files of its own, as a CSV file to its translations, is
		# left to Godot
		if imported_to.is_empty() or str(config.get_value("remap", "importer", "")) in ["keep", "skip"]:
			continue
		_renamer.add_imported(path, imported_to)
		imported_types[path] = str(config.get_value("remap", "type", ""))

	# What the project settings name, like the autoloads, the main scene or a theme, which goes without saying.
	# The settings that only the editor goes by say nothing about the game, as the colors of folders
	var project_settings : PackedStringArray = FileAccess.get_file_as_string("res://project.godot").split("\n")
	var section : String
	var section_header := RegEx.create_from_string("^\\[([A-Za-z0-9_]+)\\]\\s*$")
	for i in project_settings.size():
		var header : RegExMatch = section_header.search(project_settings[i])
		if header:
			section = header.get_string(1)
		elif section in EDITOR_SETTINGS:
			project_settings[i] = ""
	_renamer.keep_named_in("res://project.godot", "\n".join(project_settings), true)
	for path : String in _autoloads:
		_renamer.keep(path)

	# The settings of an import may name files, as the fallbacks of a font, where the path cannot be replaced
	for import_path : String in import_settings:
		_renamer.keep_named_in(import_path, import_settings[import_path])

	# What an imported file uses, as a model its images, is named in the file it was imported to, where the
	# path cannot be replaced. Images and sounds use nothing
	for path : String in imported_types:
		var type : String = imported_types[path]
		if type.begins_with("CompressedTexture") or type.begins_with("AudioStream") or type in ["Image", "BitMap", "DPITexture"]:
			continue
		for dependency in ResourceLoader.get_dependencies(path):
			# As "path", or as "uid::type::path"
			var parts : PackedStringArray = dependency.split("::")
			_renamer.keep_named(path, 0, parts[0])
			if parts.size() >= 3:
				_renamer.keep_named(path, 0, parts[2])

	# The data files, which may name files by their paths. Only those the game gets to read: a file that
	# is no resource, as a JSON file is one, is exported when the preset includes it, and a hidden one never
	var included : PackedStringArray = get_export_preset().get_include_filter().split(",", false)
	for ext in _FileRenamer.DATA_EXTENSIONS:
		for path in _get_files("res://", "." + ext):
			if path.begins_with(_addon_path) or path.begins_with("res://export_presets.cfg") or _is_excluded(path, excluded):
				continue
			if path.get_file().begins_with(".") or !(ResourceLoader.exists(path) or _is_excluded(path, included)):
				continue
			var file : FileAccess = FileAccess.open(path, FileAccess.READ)
			if file and file.get_length() <= 1 << 22:
				_renamer.keep_named_in(path, file.get_as_text())

	# The values of scenes and resources which are not the path of a file, but may begin some, or be the
	# path of the file something was imported to
	for path in files:
		if path.get_extension() in ["tscn", "tres"]:
			var text : String = FileAccess.get_file_as_string(path)
			for found in _FileRenamer.c_quoted.search_all(text):
				var named : String = found.get_string(1)
				if named.begins_with("res://") and !_renamer.is_renamed_file(named):
					_renamer.keep_named(path, text.count("\n", 0, found.get_start()) if found.get_start() > 0 else 0, named)

	# The strings of the scripts: a path of a file is replaced, anything else that names one keeps it
	var replaced : Array # As [the token, the path it names]
	for obfuscator : _ScriptObfuscator in _src_obfuscators.values():
		var file : String = obfuscator.path if obfuscator.path.ends_with(".gd") else obfuscator.path.substr(0, obfuscator.path.rfind(":"))
		for found in obfuscator.find_path_strings():
			var text : String = found[0].get_value(false)
			if found[2]:
				# Relative to the script, which may get a path in another folder
				replaced.append([found[0], file.get_base_dir().path_join(text).simplify_path()])
			elif _renamer.is_renamed_file(text):
				replaced.append([found[0], text])
			elif text.begins_with("uid://"):
				# Since Godot 4.7, the uid cache of an export holds the paths of the source, so the uid gives way
				# to the path of its file
				var id : int = ResourceUID.text_to_id(text)
				if ResourceUID.has_id(id) and _renamer.is_renamed_file(ResourceUID.get_id_path(id)):
					replaced.append([found[0], ResourceUID.get_id_path(id)])
			else:
				for named in _FileRenamer.c_unquoted.search_all(text):
					_renamer.keep_named(file, found[1], named.get_string())
		# The name of a file may be put together with the folder of another
		for found in obfuscator.find_plain_strings():
			_renamer.keep_by_name(file, found[1], found[0])

	# Since Godot 4.7, an export only keeps the classes of the scripts it finds by the paths of the source
	if Engine.get_version_info().hex >= 0x040700:
		var classes : int = 0
		for class_data : Dictionary in ProjectSettings.get_global_class_list():
			if _renamer.is_renamed_file(class_data.path):
				_renamer.keep(class_data.path)
				classes += 1
		if classes > 0:
			print("GDMaim - The %d scripts with a class_name keep their paths, as Godot exports only the classes of the paths of the source since 4.7." % classes)

	# The folders whose scripts have their own rules for warnings, as res://addons, which leaves the warnings
	# of addons out, and which a script would no longer go by in another folder
	var folders : PackedStringArray
	var rules : Variant = ProjectSettings.get_setting("debug/gdscript/warnings/directory_rules", null)
	if rules is Dictionary:
		for folder : Variant in rules:
			folders.append(str(folder).trim_suffix("/"))
	elif ProjectSettings.get_setting("debug/gdscript/warnings/exclude_addons", true):
		folders.append("res://addons")

	_renamer.assign(_symbols._seed, settings.symbol_prefix, folders)
	# Converting a scene or a resource to binary loads what it depends on, which is not yet at its new path
	_binash.formo.renamed = _renamer.get_sources()
	for found in replaced:
		found[0].set_value(found[0].decorator + _renamer.get_path(found[1]))
	for message in _renamer.get_messages():
		print(message)


# Makes the script print the name of the source map as soon as it enters the tree
func _inject_source_map_name(obfuscator : _ScriptObfuscator) -> void:
	var injection_code : String = 'print("GDMaim - Source map \'' + _source_map_filename + '\'\\n");'
	var lines : Array[_Tokenizer._Line] = obfuscator.tokenizer.get_output_lines()

	for l in lines.size():
		if lines[l].get_indentation() != 0:
			continue

		# func _enter_tree of the script itself, and not that of an inner class
		var name_at : int = -1
		for i in lines[l].tokens.size():
			if lines[l].tokens[i].is_keyword("func"):
				var j : int = i + 1
				while j < lines[l].tokens.size() and lines[l].tokens[j].is_whitespace():
					j += 1
				if j < lines[l].tokens.size() and lines[l].tokens[j].get_value() == "_enter_tree":
					name_at = j
				break
		if name_at == -1:
			continue

		# The colon that begins its body
		var depth : int = 0
		var colon_line : int = l
		var colon_at : int = name_at + 1
		var found : bool = false
		while colon_line < lines.size():
			var tokens : Array[_Token] = lines[colon_line].tokens
			while colon_at < tokens.size():
				if tokens[colon_at].is_punctuator("("):
					depth += 1
				elif tokens[colon_at].is_punctuator(")"):
					depth -= 1
				elif tokens[colon_at].is_punctuator(":") and depth == 0:
					found = true
					break
				colon_at += 1
			if found:
				break
			colon_line += 1
			colon_at = 0
		if !found:
			break

		# A body on the same line goes on behind the injected code, one below is put behind its indentation
		for i in range(colon_at + 1, lines[colon_line].tokens.size()):
			var token : _Token = lines[colon_line].tokens[i]
			if !token.is_whitespace() and !token.is_comment() and !token.is_line_break():
				lines[colon_line].insert_token(colon_at + 1, _Token.new(_Token._Type.LITERAL, injection_code, -1, -1))
				return
		for body_line in range(colon_line + 1, lines.size()):
			if lines[body_line].has_statement():
				lines[body_line].insert_token(1 if lines[body_line].get_indentation() > 0 else 0, _Token.new(_Token._Type.LITERAL, injection_code, -1, -1))
				return
		break

	# The script has none, so it gets one. That of a script it extends still has to run.
	var code : String = 'func _enter_tree() -> void:\n\t' + injection_code
	var script : Script = load(obfuscator.path) as Script
	var base : Script = script.get_base_script() if script else null
	if base:
		for method in base.get_script_method_list():
			if method.name == "_enter_tree":
				code += "super()"
				break
	obfuscator.tokenizer.insert_output_line(lines.size(), _Tokenizer._Line.new([_Token.new(_Token._Type.LITERAL, code, -1, -1)]))


# Undoes the escaping of a string in a text resource
static func _unescape(text : String) -> String:
	var placeholder : String = String.chr(0xE000)
	return text.replace("\\\\", placeholder).replace("\\\"", '"').replace(placeholder, "\\")


func _obfuscate_resource(path : String, source_data : String) -> String:
	var obfuscator := _ResourceObfuscator.new(path)
	_res_obfuscators[path] = obfuscator
	
	var codes : Array[String] = []
	var index : int = 0
	var embedded_path : String = str(path, ":", index)
	while _src_obfuscators.has(embedded_path):
		codes.append(_obfuscate_script(embedded_path))
		_src_obfuscators.erase(embedded_path) #Resource map consumed
		index += 1
		embedded_path = str(path, ":", index)
	
	_Logger.swap(obfuscator)
	_Logger.write("---------- " + " Obfuscating resource " + path + " ----------\n")
	
	obfuscator.run(source_data, _symbols)
	for warning in obfuscator.warnings:
		push_warning(warning)
	if _renamer:
		obfuscator.set_data(_renamer.rename_in(obfuscator.get_data()))

	var data : String = obfuscator.get_data()
	if codes.size() > 0:
		# Each script takes the place of the one it was made from
		var result : String
		var from : int = 0
		var matches : Array[RegExMatch] = _rgx.search_all(data)
		for i in mini(matches.size(), codes.size()):
			var code : String = codes[i].strip_edges().replace("\\", "\\\\").replace('"', "\\\"")
			result += data.substr(from, matches[i].get_start(1) - from) + code + "\n"
			from = matches[i].get_end(1)
		obfuscator.set_data(result + data.substr(from))

	return obfuscator.get_data()


# Corrects settings the export cannot work with
func _validate_settings() -> void:
	if settings.preprocessor_prefix.strip_edges().is_empty():
		push_warning("GDMaim - The preprocessor prefix is empty, '%s' is used instead." % _Settings.DEFAULT_PREPROCESSOR_PREFIX)
		settings.preprocessor_prefix = _Settings.DEFAULT_PREPROCESSOR_PREFIX
	if settings.symbol_characters.is_empty():
		push_warning("GDMaim - The character list of the name generator is empty, the default one is used instead.")
		settings.symbol_characters = _Settings.DEFAULT_SYMBOL_CHARACTERS


static func _multi_split(source : String, delimeters : String) -> PackedStringArray:
	var splits := PackedStringArray()
	
	var i : int = 0
	var last : int = 0
	while i < source.length():
		for d in delimeters:
			if source[i] == d:
				var split : String = source.substr(last, i - last)
				if split:
					splits.append(split)
				last = i + 1
				break
		i += 1
	
	if last < i:
		splits.append(source.substr(last, i - last))
	
	return splits


static func _get_files(path : String, ext : String) -> PackedStringArray:
	var files : PackedStringArray
	var dirs : Array[String] = [path]
	var addon_path : String = _addon_path.trim_suffix("/")
	while dirs:
		var dir : String = dirs.pop_front()
		for sub_dir in DirAccess.get_directories_at(dir):
			if !sub_dir.begins_with("."):
				var new_dir : String = dir.path_join(sub_dir)
				if FileAccess.file_exists(new_dir.path_join(".gdignore")):
					continue
				elif new_dir.begins_with(addon_path):
					if new_dir.trim_suffix("/") == addon_path:
						continue
				dirs.append(new_dir)
		for file in DirAccess.get_files_at(dir):
			if file.replace(".remap", "").ends_with(ext):
				files.append(dir.path_join(file))
	files.sort()
	
	return files


static func _write_file_str(path : String, text : String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(text)
		file.close()
		return true
	return false


static func _build_data_path(path : String) -> void:
	if !DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
	_write_file_str(path + "/.gdignore", "")


func strip(path : String) -> String:
	var out : String = ""
	
	var resources : PackedStringArray = _ResourceObfuscator.Resources
	if FileAccess.file_exists(path) and path.get_extension().begins_with(resources[resources.size() - 1]):
		if Engine.has_singleton(&"GDShedor"):
			for _settings in Engine.get_main_loop().get_nodes_in_group(&"GDShedor"):
				if _settings.has_method(&"set_buffer"):
					var instance : Object = Engine.get_singleton(&"GDShedor")
					var data : String = FileAccess.get_file_as_string(path)
					instance.notification(3164312)
					_settings.call(&"set_buffer", data)
					instance.notification(2162314)
					out = instance.get_data()
					
					var err : Variant = instance.call(&"get_error")
					if err is int:
						if err == OK:
							print("[GDShedor] Export OK {0}".format([path]))
						else:
							out = ""
							printerr("[GDShedor] Export Error Code {0} : {1} ".format([err, path]))
					break
	
		elif _Settings.current.strip_comments:
			var data : String = FileAccess.get_file_as_string(path)
			var idx : int = 0
			for x : RegExMatch in _ResourceObfuscator.c_strip.search_all(data):
				out += data.substr(idx, x.get_start() - idx)

				if not x.get_string(1).is_empty():
					out += x.get_string(1)
				
				idx = x.get_end()

			if idx < data.length():
				out += data.substr(idx, -1)
				
	return out

static func _generate_uuid(path : String) -> String:
	var bytes : PackedByteArray
	var idx : int = 0
	for i in 16: # I have no idea how well this actually works
		var byte : int = hash(idx) % 256
		for j in int(ceil(path.length() / 4)):
			byte = (byte + path.unicode_at(idx)) % 256
			idx = posmod(idx + 1, path.length())
		bytes.append(byte)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	return "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x" % (bytes as Array)
	
