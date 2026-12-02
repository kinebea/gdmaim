extends RefCounted


const _Logger := preload("../logger.gd")
const _Settings := preload("../settings.gd")
const _StringRef := preload("string_ref.gd")
const _AST := preload("script/parser/ast.gd")

# The type of a variable set to what a function returns, ahead of the name of that function
const RETURNED_BY : String = "returned by "
const VALUE_OF : String = "value of "
# What a variable is set to, where it is declared and where it is assigned in its script
const SET_TO_DICTIONARY : int = 1
const SET_TO_OTHER : int = 2

var settings : _Settings

var _seed : int
var _locked_symbols : Dictionary
var _global_symbols : Dictionary
var _local_symbols : Array[_Symbol]
var _export_symbols : Dictionary
var _symbol_paths : Array[_SymbolPath]
var _id_list : PackedStringArray
var _id_table : Dictionary
var _unique_ids : Dictionary

var _custom_seed : int = 0
var _class_names : Dictionary
var _used_ids : Dictionary
var _global_types : Dictionary # The type each declaration of a member name is written with, or "" where they differ
# The parameters of the functions that look for the name they are given among the names of members, or give
# it where a name is expected, as in get(property), by the function: { index of the parameter: [its name,
# the function the names are read from or the name is given to, whether it is given] }
var _name_parameters : Dictionary
var _name_members : Dictionary # The members given alone where a name is expected, as in get(property), by name: [path, line, the function given it]
var _typed_members : Dictionary # The names of members that some declaration gives a type
var _dictionary_keys : Dictionary # The names written as the key of a dictionary, as in { key = 1 } or { "key": 1 }, with where the first is: [path, line]
var _autoloads : Dictionary # The names of the autoloads

# Words a generated name must not be, on top of the names that are locked
const RESERVED : PackedStringArray = ["if", "elif", "else", "for", "while", "match", "when", "break", "continue", "pass", "return", "class", "class_name", "extends", "is", "in", "as", "self", "super", "signal", "func", "static", "const", "enum", "var", "breakpoint", "preload", "await", "yield", "assert", "void", "and", "or", "not", "namespace", "trait", "true", "false", "null", "PI", "TAU", "INF", "NAN"]


func _init(settings : _Settings) -> void:
	self.settings = settings
	_seed = hash(str(settings.symbol_seed if !settings.symbol_dynamic_seed else int(Time.get_unix_time_from_system())))


func lock_symbol_name(name : String) -> void:
	_locked_symbols[name] = true


## Gives a member back the name it is renamed from, as if it were locked, once obfuscate_symbols() has
## renamed it. Whether it could: not when another member has been given that name
func keep_name(name : String) -> bool:
	var symbol : _Symbol = _global_symbols.get(name)
	if !symbol or symbol.get_name() == name or _used_ids.has(name):
		return false
	lock_symbol_name(name)
	rename_symbol(symbol, name)
	return true


func lock_symbol(symbol : _Symbol) -> void:
	var lidx : int = _local_symbols.find(symbol)
	if lidx != -1:
		_local_symbols.remove_at(lidx)
	else:
		lock_symbol_name(symbol.get_name())
		
func set_custom_seed(new_seed : int = 0) -> void:
	_custom_seed = new_seed

func create_symbol(ast_node : _AST._ASTNode, name : String, type : String = "") -> _Symbol:
	if ast_node.get_parent() is _AST._Sequence and ast_node.get_parent().get_parent() is _AST._Class:
		return create_global_symbol(name, type)
	else:
		return create_local_symbol(name, type)


func create_export_symbol(name : String, type : String = "") -> _Symbol:
	var symbol : _Symbol = create_global_symbol(name, type)
	_export_symbols[name] = symbol
	
	if !settings.obfuscate_export_vars:
		lock_symbol_name(name)
	
	return symbol


func create_global_symbol(name : String, type : String = "") -> _Symbol:
	var symbol : _Symbol = _global_symbols.get(name)
	if !symbol:
		symbol = _Symbol.new(name)
		_global_symbols[name] = symbol
	_global_types[name] = type if _global_types.get(name, type) == type else ""
	if type and type != "Variant":
		_typed_members[name] = true
	
	return _Symbol.new_linked(type, symbol)


func create_local_symbol(name : String, type : String = "") -> _Symbol:
	var symbol := _Symbol.new(name, type)
	_local_symbols.append(symbol)
	
	return symbol


func create_symbol_path(ast_node : _AST._ASTNode) -> _SymbolPath:
	var path := _SymbolPath.new()
	path.set_ast(ast_node)
	_symbol_paths.append(path)
	
	return path


# Classes of the project, to tell them from its enums where either may be a type
func add_class_name(name : String) -> void:
	_class_names[name] = true


func is_class_name(name : String) -> bool:
	return _class_names.has(name)


func add_autoload(name : String) -> void:
	_autoloads[name] = true


# Whether the symbol is the name of an autoload, which is a node
func is_autoload(symbol : _Symbol) -> bool:
	var root : _Symbol = symbol.get_root()
	return _autoloads.has(root.get_source_name()) and root == _global_symbols.get(root.get_source_name())


func find_global_symbol(symbol : String) -> _Symbol:
	return _global_symbols.get(symbol)


func find_export_symbol(symbol : String) -> _Symbol:
	return _export_symbols.get(symbol)


# The names of members that the method of String picks with the argument, but no longer once renamed
func find_names_lost_by(method : String, argument : String) -> PackedStringArray:
	var lost : PackedStringArray
	for name : String in _global_symbols:
		var renamed : String = _global_symbols[name].get_name()
		if renamed != name and _picks(name, method, argument) and !_picks(renamed, method, argument):
			lost.append(name)
	lost.sort()
	return lost


func add_name_parameter(function : _Symbol, index : int, parameter : String, method : String, given : bool) -> void:
	if !_name_parameters.has(function.get_root()):
		_name_parameters[function.get_root()] = {}
	_name_parameters[function.get_root()][index] = [parameter, method, given]


func get_name_parameters(function : _Symbol) -> Dictionary:
	return _name_parameters.get(function.get_root(), {})


# Takes note of a member given alone where a name is expected, as in get(property)
func add_name_member(symbol : _Symbol, path : String, line : int, method : String) -> void:
	var root : _Symbol = symbol.get_root()
	var name : String = root.get_source_name()
	if _global_symbols.get(name) == root and !_name_members.has(name):
		_name_members[name] = [path, line, method]


# Where the member of that name is first given alone where a name is expected, as [path, line, the function
# given it], or [] for nowhere
func find_name_member(name : String) -> Array:
	return _name_members.get(name, [])


static func _picks(name : String, method : String, argument : String) -> bool:
	match method:
		"begins_with": return name.begins_with(argument)
		"ends_with": return name.ends_with(argument)
		"contains": return name.contains(argument)
		"containsn": return name.containsn(argument)
		"match": return name.match(argument)
		"matchn": return name.matchn(argument)
	return false


func rename_symbol(symbol : _Symbol, target : String) -> void:
	#if _locked_symbols.has(symbol.get_name()): #NOTE obfuscation does its own check
		#return
	
	symbol.name.set_value(target)


func resolve_symbol_paths() -> void:
	# What each variable is assigned in its script, ahead of where it is read
	for symbol_path in _symbol_paths:
		if symbol_path.set_to and symbol_path.symbols.size() == 1:
			var name : String = symbol_path.symbols[0].get_name()
			var assigned : _Symbol = null
			if symbol_path.maybe_local:
				assigned = _search_symbol(symbol_path.get_ast(), name, false)
			elif symbol_path.of_self and symbol_path.get_ast():
				assigned = _search_member(symbol_path.get_ast(), name, false)
			if assigned:
				assigned.set_to |= symbol_path.set_to

	for symbol_path in _symbol_paths:
		var log : String = "Line " + str(symbol_path.line + 1) + " | " + str(symbol_path) + " |"
		
		var cur : _Symbol
		var maybe_local : bool = symbol_path.maybe_local
		# Read from a dictionary a function returns, whose keys are no members
		if symbol_path.returned_by and _is_dictionary_type(_get_type_of_value(RETURNED_BY + symbol_path.returned_by, symbol_path)):
			_Logger.swap(symbol_path.get_log())
			_Logger.write(log + " KEYS OF WHAT " + symbol_path.returned_by + "() RETURNS")
			continue
		for symbol in symbol_path.symbols:
			log += " [" + symbol.get_name() + "="
			# What it is read from, when it is read from something, as in base.symbol or read().symbol
			var base : _Symbol = cur
			var of_base : bool = symbol != symbol_path.symbols[0] or (!symbol_path.maybe_local and !symbol_path.of_self)
			if cur:
				var child : _Symbol = cur.children.get(symbol.get_name())
				log += "CHILD" if child else ""
				if !child:
					var owner : _Symbol = _class_of(cur)
					child = owner.children.get(symbol.get_name()) if owner else null
					log += "MEMBER OF " + owner.get_name() if child else ""
				cur = child
			if !cur and maybe_local:
				cur = _search_symbol(symbol_path.get_ast(), symbol.get_name(), symbol_path.is_call and symbol_path.symbols.back() == symbol)
				log += "LOCAL" if cur else ""
			elif !cur and symbol_path.of_self and symbol == symbol_path.symbols[0] and symbol_path.get_ast():
				cur = _search_member(symbol_path.get_ast(), symbol.get_name(), symbol_path.is_call and symbol_path.symbols.size() == 1)
				log += "MEMBER" if cur else ""
			if !cur:
				cur = find_global_symbol(symbol.get_name())
				log += "GLOBAL" if cur else ""
				# Known by its name alone, which a key of a dictionary may have as well
				if cur and of_base and !(symbol_path.is_call and symbol == symbol_path.symbols.back()) and _is_of_no_known_type(base, symbol_path):
					symbol.by_name = true
			if cur:
				symbol.link(cur)
				# The keys of a dictionary are strings and no members, also those of a Dictionary[K, V]
				if _is_dictionary(cur, symbol_path):
					break
			else:
				log += "?"
			maybe_local = false
			log += "]"
		
		_Logger.swap(symbol_path.get_log())
		_Logger.write(log)


# The named class that the symbol is declared to be of, as in "var fsm : FSM". A member declared in another
# script is known by its name, so each declaration of that name has to be written with the same class
func _class_of(symbol : _Symbol) -> _Symbol:
	var type : String = symbol.type
	var global : _Symbol = _global_symbols.get(symbol.get_name())
	if !type and global and symbol.get_root() == global:
		type = _global_types.get(symbol.get_name(), "")
	return find_global_symbol(type) if is_class_name(type) else null


# Whether what a member is read from may be anything: nothing that is known, or a variable declared without
# a type or as a Variant, which is no constant nor a named class
func _is_of_no_known_type(base : _Symbol, symbol_path : _SymbolPath) -> bool:
	if !base:
		return true
	if base.is_constant or is_class_name(base.get_name()):
		return false
	# A member known by its name alone, of the script it extends or of another, when no declaration gives it a type
	if base == _global_symbols.get(base.get_name()):
		return !_typed_members.has(base.get_name())
	# What ClassName.new() makes is of that class
	if base.type.begins_with(RETURNED_BY) and base.type.ends_with(".new"):
		return false
	var type : String = _get_type_of_value(base.type, symbol_path)
	return type == "" or type == "Variant"


func add_dictionary_key(name : String, path : String, line : int) -> void:
	if !_dictionary_keys.has(name):
		_dictionary_keys[name] = [path, line]


# Where the name is first written as the key of a dictionary, as [path, line], or [] if it is not
func find_dictionary_key(name : String) -> Array:
	return _dictionary_keys.get(name, [])


# Whether the symbol is of the type Dictionary, or is set to what a function returns that is declared
# to return one. That function is looked for from where the symbol is used, or among the static
# functions of the class or the autoload it is called on
func _is_dictionary(symbol : _Symbol, symbol_path : _SymbolPath) -> bool:
	# Or it is declared without a type, or as a Variant, and its script only sets it to dictionaries
	if symbol.set_to == SET_TO_DICTIONARY and (symbol.type == "" or symbol.type == "Variant"):
		return true
	# A member known by its name, read from something else, when each declaration of that name is a Dictionary
	var type : String = symbol.type
	if !type and symbol == _global_symbols.get(symbol.get_name()):
		type = _global_types.get(symbol.get_name(), "")
	return _is_dictionary_type(_get_type_of_value(type, symbol_path))


static func _is_dictionary_type(type : String) -> bool:
	return type == "Dictionary" or type.begins_with("Dictionary.")


# The type written out where what has the given type comes from: the function a value is returned by, or
# the variable or the constant it is the value of. The type itself if it is written out
func _get_type_of_value(type : String, symbol_path : _SymbolPath) -> String:
	var of_value : bool = type.begins_with(VALUE_OF)
	if !type.begins_with(RETURNED_BY) and !of_value:
		return type
	var name : String = type.trim_prefix(VALUE_OF if of_value else RETURNED_BY)
	var source : _Symbol = null
	if name.contains("."):
		# A static member of a named class, or a member of an autoload, which it has among its children
		var owner : _Symbol = find_global_symbol(name.get_slice(".", 0))
		source = owner.children.get(name.get_slice(".", 1)) if owner else null
		# Else a method of an object, known by its name, when each declaration of that name is written
		# with the same type
		if !source and !of_value:
			return _global_types.get(name.get_slice(".", 1), "")
	elif symbol_path.get_ast():
		source = _search_symbol(symbol_path.get_ast(), name, !of_value)
	# Only a type that is written out counts, so a chain of them comes to an end
	return source.type if source else ""


func obfuscate_symbols() -> void:
	if _Settings.current.custom_token_regex_buffer:
		for symbol in _local_symbols:
			var str : String = symbol.get_name()
			if !_locked_symbols.has(str) and !is_custom_lock_settings(str):
				rename_symbol(symbol, _generate_symbol_name(str, true))
		
		for symbol in _global_symbols.values():
			var str : String = symbol.get_name()
			if !_locked_symbols.has(str) and !is_custom_lock_settings(str):
				rename_symbol(symbol, _generate_symbol_name(str))
		
	else:
		for symbol in _local_symbols:
			var str : String = symbol.get_name()
			if !_locked_symbols.has(symbol.get_name()):
				rename_symbol(symbol, _generate_symbol_name(str, true))
		
		for symbol in _global_symbols.values():
			var str : String = symbol.get_name()
			if !_locked_symbols.has(str):
				rename_symbol(symbol, _generate_symbol_name(str))

func is_custom_lock_settings(str : String) -> bool:
	for rgx in _Settings.current.get_tokens_rgx():
		if null != rgx.search(str):
			_locked_symbols[str] = true
			return true
	return false

func obfuscate_string_global(str : String) -> String:
	return _generate_symbol_name(str) if settings.obfuscation_enabled and !_locked_symbols.has(str) and !is_custom_lock_settings(str) else str


func _search_symbol(ast_node : _AST._ASTNode, name : String, is_func : bool) -> _Symbol:
	var from : _AST._ASTNode = ast_node # Where the search came from, at first the place of use
	
	ast_node = ast_node.get_parent()
	while ast_node:
		var children : Array = ast_node.get_children()
		if from is _AST._Sequence and not ast_node is _AST._Sequence:
			# The statements of its block have been searched, which leaves what the node itself declares
			if ast_node is _AST._Func:
				children = ast_node.params
			elif ast_node is _AST._For:
				children = [ast_node.iterator]
			else:
				children = []
		
		# Members of a class can be used ahead of their declaration, unlike anything else
		var any_order : bool = ast_node is _AST._Sequence and ast_node.get_parent() is _AST._Class
		
		# The last declaration ahead of the place of use counts, as the branches
		# of a match may each bind the same name
		var found : _Symbol = null
		for child in children:
			if child == from:
				if any_order:
					continue
				break
			elif child is _AST._SymbolDeclaration and child.symbol and child.symbol.get_name() == name and (child is _AST._Func == is_func):
				found = child.symbol
				if any_order:
					break
		if found:
			return found
		if ast_node is _AST._Class:
			found = _search_inherited(ast_node, name, is_func)
			if found:
				return found
		
		from = ast_node
		ast_node = ast_node.get_parent()
	
	return null


# A member of the class the node is in, or of one it extends in the same script, as in self.name
func _search_member(ast_node : _AST._ASTNode, name : String, is_func : bool) -> _Symbol:
	while ast_node and not ast_node is _AST._Class:
		ast_node = ast_node.get_parent()
	if !ast_node:
		return null
	for child in ast_node.body.statements:
		if child is _AST._SymbolDeclaration and child.symbol and child.symbol.get_name() == name and (child is _AST._Func == is_func):
			return child.symbol
	return _search_inherited(ast_node, name, is_func)


# A member that a class has from the inner classes of the script it extends, one after the other
func _search_inherited(cls : _AST._Class, name : String, is_func : bool) -> _Symbol:
	var seen : Array[_AST._Class] = [cls]
	while cls.ext and cls.ext.symbols.size() == 1:
		cls = _find_inner_class(cls, cls.ext.symbols[0].get_name())
		if !cls or seen.has(cls):
			return null
		seen.append(cls)
		for child in cls.body.statements:
			if child is _AST._SymbolDeclaration and child.symbol and child.symbol.get_name() == name and (child is _AST._Func == is_func):
				return child.symbol
	return null


# The inner class of the given name that is seen from the given node
func _find_inner_class(from : _AST._ASTNode, name : String) -> _AST._Class:
	var node : _AST._ASTNode = from.get_parent()
	while node:
		if node is _AST._Sequence:
			for child in node.statements:
				if child is _AST._Class and child.symbol and child.symbol.get_name() == name:
					return child
		node = node.get_parent()
	return null


func _generate_symbol_name(source_name : String, unique : bool = false) -> String:
	if !unique and _id_table.has(source_name) and _custom_seed == 0:
		return _id_table[source_name]
	
	var random := RandomNumberGenerator.new()
	
	var target_length : int = maxi(1, settings.symbol_target_length)
	var id : String
	
	if _custom_seed != 0:
		random.seed = hash(source_name) + source_name.length() + _custom_seed
		
		var _id : String = settings.symbol_prefix
		for j in target_length:
			_id += settings.symbol_characters[random.randi() % settings.symbol_characters.length()]
		id = _to_identifier(_id)
		
	else:
		random.seed = hash(source_name) + source_name.length() + _seed
	
		while !id or _is_taken(id):
			var _id : String = settings.symbol_prefix
			for j in target_length:
				_id += settings.symbol_characters[random.randi() % settings.symbol_characters.length()]
			_id = _to_identifier(_id)
			if !id and unique and _used_ids.has(_id):
				_unique_ids[source_name] = _unique_ids.get(source_name, 0) + 1
				random.seed += _unique_ids[source_name]
			else:
				target_length += 1
			id = _id
		
		_id_list.append(id)
		_used_ids[id] = true
		if !unique:
			_id_table[source_name] = id
		
	return id


# Whether a generated name cannot be used
func _is_taken(id : String) -> bool:
	return _used_ids.has(id) or _locked_symbols.has(id) or RESERVED.has(id)


# A name cannot begin with a digit, which it would with a prefix that is empty or begins with one
func _to_identifier(id : String) -> String:
	return "_" + id if id.is_empty() or (id[0] >= "0" and id[0] <= "9") else id


class _Symbol extends RefCounted:
	var name : _StringRef
	var source_name : String
	var type : String
	var children : Dictionary
	var string_params : Array
	var parent : _Symbol
	var set_to : int # SET_TO_DICTIONARY and SET_TO_OTHER, of a variable
	var is_constant : bool
	var by_name : bool # Read from something of no known type, and linked to a member by its name alone

	static func new_linked(type : String, ref : _Symbol) -> _Symbol:
		var symbol := _Symbol.new(ref.source_name, type)
		symbol.link(ref)
		return symbol
	
	func _init(name : String, type : String = "") -> void:
		self.name = _StringRef.new(name)
		self.source_name = name
		self.type = type
	
	func _to_string() -> String:
		return str(name) if !type else str(name) + ":" + type
	
	func get_name() -> String:
		return name.get_value()
	
	func get_source_name() -> String:
		return source_name
	
	func add_child(other : _Symbol) -> void:
		children[other.name.get_value()] = other
	
	func add_string_param(idx : int) -> void:
		if !string_params.has(idx):
			string_params.append(idx)
	
	func has_string_params() -> bool:
		return !string_params.is_empty()
	
	func is_string_param(idx : int) -> bool:
		return string_params.has(idx)
	
	func link(other : _Symbol) -> void:
		name.link(other.name)
		parent = other
		children.merge(other.children)
		other.children = children
		string_params = string_params + other.string_params
		other.string_params = string_params
	
	func get_root() -> _Symbol:
		return parent.get_root() if parent else self


class _SymbolPath:
	var ast : WeakRef
	var symbols : Array[_Symbol]
	var is_call : bool = false
	var maybe_local : bool = true
	var of_self : bool = false # Whether it comes after "self.", which makes it a member of the class
	var returned_by : String # The function it is read from what it returns, as in read().key or object.read().key
	var set_to : int # SET_TO_DICTIONARY or SET_TO_OTHER, when the path is a variable that is assigned
	var log : WeakRef
	var line : int
	
	func _to_string() -> String:
		var str : String
		for symbol in symbols:
			str += str(symbol) + "."
		return str.trim_suffix(".")
	
	func add(name : String) -> _Symbol:
		var symbol := _Symbol.new(name)
		symbols.append(symbol)
		return symbol
	
	func set_ast(ast : _AST._ASTNode) -> void:
		self.ast = weakref(ast)
	
	func get_ast() -> _AST._ASTNode:
		return ast.get_ref() as _AST._ASTNode if ast else null
	
	func set_log(log : Variant) -> void:
		self.log = weakref(log)
	
	func get_log() -> Variant:
		return log.get_ref() if log else null
