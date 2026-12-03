@tool
extends RefCounted


const _Settings := preload("settings.gd")

enum _ExportMode {
	TEXT = 0,
	BINARY,
	COMPRESSED,
}

const DEFAULT_SYMBOL_CHARACTERS : String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"
const DEFAULT_PREPROCESSOR_PREFIX : String = "##"

var obfuscation_enabled : bool = true
var shuffle_top_level : bool = true
var inline_constants : bool = false
var inline_enums : bool = false
var obfuscate_export_vars : bool = true
var keep_warned_names : bool = true
var rename_files : bool = true
var rename_imported_files : bool = true
var obfuscate_signals : bool = true
var symbol_target_length : int = 30
var symbol_prefix : String = "__"
var symbol_characters : String = DEFAULT_SYMBOL_CHARACTERS
var symbol_seed : int = 0
var symbol_dynamic_seed : bool = false
var strip_comments : bool = true
var strip_empty_lines : bool = true
var strip_extraneous_spacing : bool = true
var strip_editor_annotations : bool = true
var strip_static_typing : bool = false
var strip_sequential_newlines : bool = true
var striped_static_typing_be_initialized : bool = true
var feature_filters : bool = true
var regex_filter_enabled : bool = true
var regex_filter : String = ""
var preprocessor_prefix : String = DEFAULT_PREPROCESSOR_PREFIX
var source_map_path : String = get_script().resource_path.get_base_dir() + "/source_maps"
var source_map_max_files : int = 10
var source_map_compress : bool = true
var source_map_inject_name : bool = true
var debug_scripts : PackedStringArray
var debug_resources : PackedStringArray
var obfuscate_debug_only : bool = false
var export_mode : int = _ExportMode.TEXT
var encode_strings : bool = false
var verify_scripts : bool = false

var use_custom_token_ignore_file : bool = false
var custom_token_ignore_file_path : String = "res://addons/gdmaim/user/ignore_tokens.txt"
var use_custom_token_as_regex : bool = false
var custom_token_regex_buffer : Array = []

var exclude_files : PackedStringArray = []
var _exclude_files : String = "":
	set(value):
		_exclude_files = value
		exclude_files.clear()
		for _str : String in value.split(";"):
			_str = _str.strip_edges()
			if _str.is_empty():
				continue
			# Paths are those of the project
			if !_str.contains("://"):
				_str = "res://" + _str.trim_prefix("/")
			exclude_files.append(_str)
var exclude_resources : bool = false

var space_as_tabs : int = -1:
	get:
		if space_as_tabs < 0:
			space_as_tabs = 4
			var editor : EditorSettings = EditorInterface.get_editor_settings()
			if editor:
				var value = editor.get_setting("text_editor/behavior/indent/size")
				if value is int:
					space_as_tabs = maxi(value, 1)
					
		return space_as_tabs
		
var _cfg := ConfigFile.new()
var _entries : Dictionary
var _categories : Array[_Category]
var _initialized : bool = false

static var current : _Settings

func _init(make_as_global : bool) -> void:
	initialize_settings(make_as_global)
	
func is_initialized() -> bool:
	return _initialized
	
func initialize_settings(make_as_global_settings : bool = false, force_load_config : bool = false) -> void:
	if make_as_global_settings and current != self:
		current = self
	
	if _initialized and !force_load_config:
		return
	
	set_category("obfuscator", "Obfuscation")
	add_entry("obfuscation_enabled", "enabled", "Enable Obfuscation", "If false, skip obfuscation entirely, but still allow post-processing to take place.")
	add_entry("obfuscate_export_vars", "export_vars", "Obfuscate Export Vars", "If true, obfuscate export variables.\nNote: Requires scenes and resources which modify custom export vars to be saved as '*.tscn' and '*.tres', respectively.")
	add_entry("keep_warned_names", "keep_warned_names", "Keep Warned Names", "If true, a member keeps its name when GDMaim finds that something would no longer find it once renamed, like get(\"speed\"), a name built from a string or a value of a scene given to get(). The export prints each name kept, and where.\nIf false, they are renamed and the export warns about them instead, saying which hint would keep them working.")
	add_entry("rename_files", "rename_files", "Rename Files", "If true, the scripts, scenes and resources saved as text ('.gd', '.tscn', '.tres', '.gdshader') are exported under random names, all in res:// (those of addons in res://addons, for their warnings), and the paths that name them are changed along with them.\nA file keeps its path when the project settings name it, like an autoload, when a data file names it, or when a script builds its path, as in \"res://levels/\" + name. The export prints each one that keeps its path for that.")
	add_entry("rename_imported_files", "rename_imported_files", "Rename Imported Files", "If true, the files Godot imports, like images, sounds, fonts and models, are exported under random names as well, along with the files they were imported to.\nA file keeps its path for the same reasons as with 'Rename Files', and when an imported file uses it, as a model its images.\n\nRequires 'Rename Files' Enabled")
	#add_entry("obfuscate_signals", "signals", "Obfuscate Signals", "If true, obfuscate signals.")
	add_entry("shuffle_top_level", "shuffle_top_level", "Shuffle Top-Level Declarations", "If true, shuffles all top-level declarations of variables, functions, signals, etc.")
	# Under another key than the one this setting had while it did nothing, which every configuration saved as true
	add_entry("inline_constants", "inline_constants", "Inline Constants", "If true, the value of a constant is put where its name is used.\nNote: Only for a bool, a number, a String, a Color or a Vector(2/3/4)(i). A constant of a class has to be the only member of its name in the project, and is replaced where its name stands by itself, or after self or the name of its class.\nThe constants stay declared.")
	add_entry("inline_enums", "inline_enum_keys", "Inline Enums", "If true, the value of a key of an enum is put where the key is used.\nNote: An enum has to be the only member of its name in the project, and a key is replaced where it follows the name of its enum. The value of a key has to be written as a number, or counted on from one that is.\nThe enums stay declared, as they may be used as a type or for their keys.")
	add_entry("preprocessor_prefix", "preprocessor_prefix", "Preprocessor Prefix", "Sets the prefix to use for preprocessor hints.")
	
	set_category("post_process", "Post Processing")
	add_entry("strip_comments", "strip_comments", "Strip Comments", "If true, remove all comments.")
	add_entry("strip_empty_lines", "strip_empty_lines", "Strip Empty Lines", "If true, remove all empty lines.")
	add_entry("strip_extraneous_spacing", "strip_extraneous_spacing", "Strip Extraneous Spacing", "If true, remove all irrelevant spaces and tabs.")
	add_entry("strip_editor_annotations", "strip_editor_annotations", "Strip Editor Annotations", "If true, remove the annotations only the editor uses, like @export_group, @icon and @warning_ignore.\n@export on a variable stays, since it also decides what duplicate() and saving copy.")
	add_entry("strip_static_typing", "strip_static_typing", "Strip Static Typing", "If true, remove all static typing like [int, String, Objects, CustomObjects, ...] take in mind this can remove the performance benefit with the static typing practice.\nExported variables keep their type, as do variables without a value whose type might be an enum.")
	add_entry("strip_sequential_newlines", "strip_sequential_newlines", "Strip Sequential New Lines","Strip New Lines Whenever Possible On Sequential Syntax")
	add_entry("striped_static_typing_be_initialized", "striped_static_typing_be_initialized", "Initialize stripped typed variables", "(This action is complement of: Strip Static Typing)\nIf true, uninitalized typed variables that typed have been removed will be initialized; this will be useful for developers who frequently perform operations with these uninitialized typed variables, avoiding type definition errors.")
	
	add_entry("regex_filter_enabled", "regex_filter_enabled", "Strip Lines Matching RegEx", "If true, any lines matching the regular expression will be removed from the obfuscated code.")
	add_entry("regex_filter", "regex_filter", "", "Enter Regular Expression")
	add_entry("feature_filters", "feature_filters", "Process Feature Filters", "If true, export template feature tags may be used to filter code.")
	add_entry("export_mode", "export_mode", "Export Mode", "Sets the exported script format.\nText: easier debugging\nBinary: faster loading\nCompressed: smaller files").set_custom_type(_Entry._CustomType.OPTIONS, ["Text", "Binary", "Compressed"])
	add_entry("encode_strings", "encode_strings", "Encode Strings", "If true, the strings of scripts are exported Base64 encoded and decoded when the game runs, so that their text does not show in the exported scripts.\nNote: This is no encryption, anyone who reads the scripts can decode them. Decoding takes time whenever the line runs.\nStrings which have to be constants stay as they are, like the ones in constants, annotations, match patterns and preload().")
	add_entry("verify_scripts","verify_scripts", "Check Exported Scripts", "If true, loads every script of the exported pack once the export is done and reports the ones that do not compile, with the line and the names of the source.\nNote: Runs the static initializers of the scripts and _init() of the autoloads. Only for exports which write a pack file.")
	
	set_category("id", "Name Generator")
	add_entry("symbol_prefix", "prefix", "Prefix", "Sets the prefix to use for all generated names.")
	add_entry("symbol_characters", "character_list", "Character List", "A list of characters which the obfuscator will pick from, when generating names.")
	add_entry("symbol_target_length", "target_length", "Target Name Length", "Sets the name length, excluding prefix, which the obfuscator tries to target when generating names.")
	add_entry("symbol_seed", "seed", "Seed", "Sets the seed to use to generate names. A seed will always generate the same name for a given symbol.\nNote: 'Use Dynamic Seed' overrides this setting.")
	add_entry("symbol_dynamic_seed", "dynamic_seed", "Use Dynamic Seed", "If true, generate an unique seed on every export.\nNote: Overrides 'Seed'.\nNot recommended as it might negatively affect delta updates.")
	
	set_category("source_mapping", "Source Mapping")
	add_entry("source_map_path", "filepath", "Output Path", "Source maps will get saved to this path upon export.")
	add_entry("source_map_max_files", "max_files", "Max Files", "Sets the maximum amount of source map files allowed.")
	add_entry("source_map_compress", "compress", "Compress", "If true, source maps will be compressed upon export.")
	add_entry("source_map_inject_name", "inject_name", "Inject Name", "If true, upon export, injects a print statement of the associated source map's filename into the first enabled autoload. This does not affect your source code. Makes selecting the right source map very easy, when a player/user reports an error and shares their logfile.")
	
	set_category("exclude_files_category", "Exclusion")
	add_entry("_exclude_files", "multi_filepath", "Path", "Select files or folders to be excluded from obfuscation; excluded scripts will maintain compatibility with the other obfuscated scripts.\nPaths are separated by ';' and start at res://, like 'res://addons/some_addon;res://scripts/save_data.gd'.").set_custom_type(_Entry._CustomType.MULTI_FILE_PATH, "")
	add_entry("exclude_resources", "resources", "Exclude Resources", "If true, resources like PackedScenes will be ignored during scanning.\nThis is useful if you typically have a lot of embedded resources in your resources and causing problems such as freezing.\n\n(WARNING) This could cause errors if you reference scripts within your packaged scenes, such as signals or exported variables. (Source of embedded scripts are the exception)\n\nRemember that this can be solved by following the best practices recommended in the official repository.")
	add_entry("use_custom_token_ignore_file", "custom_tokens_enabled", "Custom Tokens File", "If true, any token defined by you in\n'{0}'\nwill be ignored".format([custom_token_ignore_file_path]))
	add_entry("use_custom_token_as_regex", "custom_tokens_as_regex_enabled", "Custom Tokens as regex", "If true, any token defined by you in\n'{0}'\nwill be read as regex setence.\n\nRequire 'Custom Tokens File' Enabled".format([custom_token_ignore_file_path]))
	
	#set_category("debug", "Debug")
	#add_entry("debug_scripts", debug_scripts", "", "")
	#add_entry("debug_resources", debug_resources", "", "")
	#add_entry("obfuscate_debug_only", "obfuscate_debug_only", "", "")
	
	deserialize()
	
	_initialized = true


func set_category(cfg_region : String, visible_name : String) -> void:
	_categories.append(_Category.new(cfg_region, visible_name))


func add_entry(var_name : String, cfg_key : String, visible_name : String, tooltip : String) -> _Entry:
	_entries[var_name] = _Entry.new(var_name, _categories.back().cfg_region, cfg_key, visible_name, tooltip)
	_categories.back().entries.append(_entries[var_name])
	_cfg.set_value(_categories.back().cfg_region, cfg_key, get(var_name))
	return _entries[var_name]


func serialize() -> void:
	_write_entries()
	if !DirAccess.dir_exists_absolute(_get_cfg_dir()):
		DirAccess.make_dir_recursive_absolute(_get_cfg_dir())
		
	_cfg.save(_get_cfg_dir() + "/export.cfg") # portable
	
	if !DirAccess.dir_exists_absolute("res://.gdmaim"):
		DirAccess.make_dir_absolute("res://.gdmaim")
		
	if !FileAccess.file_exists("res://.gdmaim/.gdignore"):
		var file : FileAccess = FileAccess.open("res://.gdmaim/.gdignore", FileAccess.WRITE)
		if is_instance_valid(file):
			file.store_string("# gdmaim plugin settings.")
			file.close()
		
	_cfg.save("res://.gdmaim/export.cfg")


func deserialize() -> void:
	#Safe alternative settings
	if _cfg.load("res://.gdmaim/export.cfg") != OK:
		_cfg.load(_get_cfg_dir() + "/export.cfg")
	_read_entries()


func get_categories() -> Array[_Category]:
	return _categories


func _write_entries() -> void:
	for entry in _entries:
		_cfg.set_value(_entries[entry].cfg_region, _entries[entry].cfg_key, get(entry))


func _read_entries() -> void:
	for entry in _entries:
		set(entry, _cfg.get_value(_entries[entry].cfg_region, _entries[entry].cfg_key, get(entry)))


func _get_cfg_dir() -> String:
	return get_script().resource_path.get_base_dir()
	
	
func get_tokens_rgx() -> Array:
	return custom_token_regex_buffer


class _Category:
	var cfg_region : String
	var visible_name : String
	var entries : Array[_Entry]
	
	func _init(cfg_region : String, visible_name : String) ->void:
		self.cfg_region = cfg_region
		self.visible_name = visible_name


class _Entry:
	enum _CustomType {
		NONE = 0,
		OPTIONS,
		MULTI_FILE_PATH
	}
	
	var var_name : String
	var cfg_region : String
	var cfg_key : String
	var visible_name : String
	var tooltip : String
	var disabled : bool = false
	var custom_type : _CustomType = _CustomType.NONE
	var custom_data
	
	func _init(var_name : String, cfg_region : String, cfg_key : String, visible_name : String, tooltip : String) ->void:
		self.var_name = var_name
		self.cfg_region = cfg_region
		self.cfg_key = cfg_key
		self.visible_name = visible_name
		self.tooltip = tooltip
	
	func set_custom_type(custom_type : _CustomType, custom_data) -> void:
		self.custom_type = custom_type
		self.custom_data = custom_data
