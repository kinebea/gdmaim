extends RefCounted


const _Logger := preload("../../logger.gd")
const _Settings := preload("../../settings.gd")
const _SymbolTable := preload("../symbol_table.gd")
const _PreprocessorHints := preload("../script/preprocessor_hints.gd")
const Resources : PackedStringArray = ["tres", "res", "gdshader"]
const PATH_RESOURCES : PackedStringArray = ["Animation", "SceneReplicationConfig", "AnimationNodeStateMachineTransition"]

static var c_strip : RegEx = null:
	get:
		if null == c_strip:
			c_strip = RegEx.create_from_string(r"(?m)(\".*?\"|'.*?')|(\/\*[\s\S]*?\*\/|\/\/.*)")
		return c_strip

var path : String
var warnings : PackedStringArray # Of the last run()
var lost_names : Array # Of the last run(): the names in values that no longer find their member, as [line, name]

var _source_data : String
var _data : String


func _init(path : String) -> void:
	self.path = path


func run(source_data : String, symbol_table : _SymbolTable) -> bool:
	_source_data = source_data
	_data = ""
	warnings = []
	lost_names = []

	if symbol_table.settings.exclude_resources:
		_data = source_data
		return true
	
	var lines : PackedStringArray = source_data.split("\n")
	var in_string : PackedByteArray = _find_string_lines(lines)
	var out : PackedStringArray
	var resource_type : String # Of the [resource] section, as given by the header of a .tres
	var track_type : String # Of the animation track being read
	var i : int = 0
	while i < lines.size():
		var line : String = lines[i]
		if in_string[i]:
			out.append(line)
			i += 1
			continue

		if line.begins_with('[connection signal="') or line.begins_with('[node name="'):
			var node_paths : bool = false
			var tokens : PackedStringArray = line.split(" ", false)
			for token in tokens:
				if token.begins_with('signal="') or token.begins_with('method="') or token.begins_with('node_paths=PackedStringArray("') or node_paths:
					node_paths = (token.begins_with("node_paths") or node_paths) and token[-1] == ","
					
					var start : int = token.find('"')
					var end : int = token.find('"', start + 1)
					if end == -1:
						continue
					
					var name : String = token.substr(start + 1, end - (start + 1))
					var new_symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(name)
					if new_symbol:
						var quoted_at : int = line.find('"' + name + '"', line.find(token))
						line = line.substr(0, quoted_at + 1) + str(new_symbol.name) + line.substr(quoted_at + 1 + name.length())
						_Logger.write(str(i+1) + " found symbol '" + name + "' = " + str(new_symbol.name))
		
		
	
		if line.begins_with("[gd_resource"):
			resource_type = _read_string(line.get_slice(' type=', 1))
			var script_class : String = 'script_class="'
			var finder : int = line.find(script_class)
			if finder > -1:
				var start : int = finder + script_class.length()
				var end : int = line.find('"', start)
				var to_replace : String = line.substr(start, end - start)
				var new_symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(to_replace)
				if new_symbol:
					line = line.replace('script_class="{0}"'.format([to_replace]),'script_class="{0}"'.format([new_symbol.name]))
					_Logger.write(str(i+1) + " found script_class = '" + to_replace)
					
		out.append(line)
		i += 1

		if line.begins_with("[node") or line.begins_with("[sub_resource") or line.begins_with("[resource"):
			# A node with neither type nor instance is one of an instanced scene's, set from
			# outside: its script is in that scene.
			var has_script : bool = line.contains("instance=") or (line.begins_with("[node") and !line.contains("type="))
			# These hold paths to the properties and methods of scripts, without having a script
			for type : String in PATH_RESOURCES:
				if line.contains('type="' + type + '"') or (resource_type == type and line.begins_with("[resource")):
					has_script = true
			track_type = ""
			var j : int = i
			while j < lines.size():
				if in_string[j]:
					j += 1
					continue
				if lines[j].begins_with("["):
					break

				var tokens : PackedStringArray = lines[j].split(" = ", false, 1)
				if tokens.size() == 2 and tokens[0] == "script":
					has_script = true
					_Logger.write(str(i+1) + " found script " + line + " " + tokens[1])

				j += 1

			if !has_script:
				out.append_array(lines.slice(i, j))
				i = j
			else:
				j = mini(j, lines.size())
				while i < j:
					line = lines[i]
					var tokens : PackedStringArray = line.split(" = ", false, 1)
					if in_string[i]:
						pass # The text of a string, whatever it looks like
					elif tokens.size() == 2:
						# Only the tracks for properties name those of a script. Others name bones, blend shapes, etc.
						if tokens[0].begins_with("tracks/") and tokens[0].ends_with("/type"):
							track_type = _read_string(tokens[1])
						var is_track_path : bool = tokens[0].begins_with("tracks/") and tokens[0].ends_with("/path")

						if tokens[0] == "advance_expression":
							tokens[1] = _rename_expression(tokens[1], symbol_table)
							line = tokens[0] + " = " + tokens[1]
						elif tokens[1].begins_with("NodePath(") and tokens[1].contains(":") and (!is_track_path or track_type == "value" or track_type == "bezier"):
							var node_path : String = _read_string(tokens[1])
							var properties : PackedStringArray = node_path.split(":")
							var new_path : String = properties[0]
							for property in properties.slice(1):
								var new_symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(property)
								new_path += ":" + (str(new_symbol.name) if new_symbol else property)
							tokens[1] = 'NodePath("' + new_path + '")'
							line = tokens[0] + " = " + tokens[1]
							if node_path != new_path:
								_Logger.write(str(i+1) + " found node path '" + node_path + "' = " + new_path)
						
						_check_name_value(tokens[0], tokens[1], i, symbol_table)
						var new_symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(tokens[0])
						if new_symbol:
							line = str(new_symbol.name) + " = " + tokens[1]
							_Logger.write(str(i+1) + " found export var '" + tokens[0] + "' = " + str(new_symbol.name))
					elif line.begins_with('"method":'):
						var method : String = _read_string(line.trim_prefix('"method":'))
						var new_symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(method)
						if new_symbol:
							# Only the name is replaced, the line stays as it is otherwise
							var name_at : int = line.find('"' + method + '"', 8)
							line = line.substr(0, name_at + 1) + str(new_symbol.name) + line.substr(name_at + 1 + method.length())
							_Logger.write(str(i+1) + " found method '" + method + "' = " + str(new_symbol.name))

					out.append(line)
					i += 1

	_data = "\n".join(out).strip_edges(false, true) + "\n"

	return true


# Returns for every line whether it begins inside a string. A string value may span
# several lines, which then hold text and not sections or properties.
func _find_string_lines(lines : PackedStringArray) -> PackedByteArray:
	var result : PackedByteArray
	result.resize(lines.size())

	var open : bool = false
	for i in lines.size():
		result[i] = 1 if open else 0

		var line : String = lines[i]
		if !line.contains('"'):
			continue
		elif !line.contains("\\"):
			if line.count('"') % 2 == 1:
				open = !open
			continue

		var c : int = 0
		while c < line.length():
			var char : String = line[c]
			if char == "\\" and open:
				c += 1 # An escaped character, such as \"
			elif char == '"':
				open = !open
			c += 1

	return result

# Renames the properties and methods used in an expression, which is given the way it is stored: quoted and escaped
func _rename_expression(value : String, symbol_table : _SymbolTable) -> String:
	var result : String
	var id : String
	var quote : String # Of the string within the expression that is being read, if any
	var i : int = 0
	while i <= value.length():
		var char : String = value[i] if i < value.length() else ""
		var is_digit : bool = !char.is_empty() and char >= "0" and char <= "9"
		if !char.is_empty() and quote.is_empty() and (char == "_" or (char >= "a" and char <= "z") or (char >= "A" and char <= "Z") or (is_digit and !id.is_empty())):
			id += char
			i += 1
			continue

		if !id.is_empty():
			var symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(id)
			result += str(symbol.name) if symbol else id
			id = ""

		if char == "\\" and i + 1 < value.length():
			# An escaped quote begins or ends a string
			if value[i + 1] == '"' and (quote.is_empty() or quote == '"'):
				quote = "" if quote else '"'
			result += char + value[i + 1]
			i += 2
			continue
		elif char == "'" and (quote.is_empty() or quote == "'"):
			quote = "" if quote else "'"

		result += char
		i += 1

	return result


func get_source_data() -> String:
	return _source_data


func get_data() -> String:
	return _data


func set_data(custom : String) -> void:
	_data = custom


# A property that a script gives alone where a name is expected, as in get(property), set to a name that
# gets renamed, which it then no longer finds
func _check_name_value(property : String, value : String, line : int, symbol_table : _SymbolTable) -> void:
	var member : Array = symbol_table.find_name_member(property)
	value = value.strip_edges().trim_prefix("&")
	if !member or !value.begins_with('"') or !value.ends_with('"'):
		return
	var name : String = _read_string(value)
	var symbol : _SymbolTable._Symbol = symbol_table.find_global_symbol(name)
	if symbol and symbol.get_name() != name:
		lost_names.append([line, name])
		var lock : String = _Settings.current.preprocessor_prefix + _PreprocessorHints.LOCK_SYMBOLS
		warnings.append("GDMaim - %s:%d: \"%s\" is a name that gets renamed, but not in this value of %s, which %s() is given as the name at %s:%d. Add %s where it is declared to keep its name." % [path, line + 1, name, property, member[2], member[0], member[1] + 1, lock])


func _replace_first(str : String, replace : String, with : String) -> String:
	var idx : int = str.find(replace)
	if idx == -1:
		return str
	elif idx == 0:
		return with + str.substr(idx + replace.length())
	else:
		return str.substr(0, idx) + with + str.substr(idx + replace.length())


func _read_string(input : String) -> String:
	var out : String
	var str_end : String
	for char in input:
		if char == "'" or char == '"':
			if str_end:
				return out
			str_end = char
		elif str_end:
			out += char
	return out
