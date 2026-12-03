extends Node

## Runs every case and prints one line for each, which tests/run.sh reads.
##
## A case is a script in res://cases with a method run_case() that returns "ok", or says what is wrong.
## Cases that extend Node are added to the tree before they run, and a case may await.
## How the project was exported is told by the feature tags of the configuration, see tests/README.md.

func _ready() -> void:
	if OS.has_feature("crash"):
		# Errors for the log, which the configurations with this tag have translated. They come first,
		# so that the line they are on stays the same whatever cases there are
		load("res://broken/at_runtime.gd").new().start_engine()
	# Each case by its path, written out so that the path is renamed along with the file
	var cases : Dictionary = {
		"tokenizer/operators": "res://cases/tokenizer/operators.gd",
		"tokenizer/numbers": "res://cases/tokenizer/numbers.gd",
		"tokenizer/unique_names": "res://cases/tokenizer/unique_names.gd",
		"tokenizer/node_paths": "res://cases/tokenizer/node_paths.gd",
		"tokenizer/string_values": "res://cases/tokenizer/string_values.gd",
		"tokenizer/backslash": "res://cases/tokenizer/backslash.gd",
		"tokenizer/space_indent": "res://cases/tokenizer/space_indent.gd",
		"tokenizer/crlf": "res://cases/tokenizer/crlf.gd",
		"tokenizer/multiline_padding": "res://cases/tokenizer/multiline_padding.gd",
		"tokenizer/source_lines": "res://cases/tokenizer/source_lines.gd",
		"tokenizer/less_common_syntax": "res://cases/tokenizer/less_common_syntax.gd",
		"hints/anywhere": "res://cases/hints/anywhere.gd",
		"hints/string_seed": "res://cases/hints/string_seed.gd",
		"hints/string_lines": "res://cases/hints/string_lines.gd",
		"hints/empty_string": "res://cases/hints/empty_string.gd",
		"parser/lua_dictionaries": "res://cases/parser/lua_dictionaries.gd",
		"parser/dictionary_literal": "res://cases/parser/dictionary_literal.gd",
		"parser/typed_dictionary": "res://cases/parser/typed_dictionary.gd",
		"parser/engine_dictionaries": "res://cases/parser/engine_dictionaries.gd",
		"parser/keyword_keys": "res://cases/parser/keyword_keys.gd",
		"parser/member_dictionaries": "res://cases/parser/member_dictionaries.gd",
		"parser/enums": "res://cases/parser/enums.gd",
		"parser/autoload_locals": "res://cases/parser/autoload_locals.gd",
		"parser/match_patterns": "res://cases/parser/match_patterns.gd",
		"parser/scopes": "res://cases/parser/scopes.gd",
		"parser/lock_symbols": "res://cases/parser/lock_symbols.gd",
		"parser/parameters": "res://cases/parser/parameters.gd",
		"parser/generated_names": "res://cases/parser/generated_names.gd",
		"parser/class_names": "res://cases/parser/class_names.gd",
		"parser/annotated_members": "res://cases/parser/annotated_members.gd",
		"parser/member_forms": "res://cases/parser/member_forms.gd",
		"parser/newer_syntax": "res://cases/parser/newer_syntax.gd",
		"parser/global_constants": "res://cases/parser/global_constants.gd",
		"postprocess/strip_typing": "res://cases/postprocess/strip_typing.gd",
		"postprocess/feature_func": "res://cases/postprocess/feature_func.gd",
		"postprocess/member_order": "res://cases/postprocess/member_order.gd",
		"postprocess/script_annotations": "res://cases/postprocess/script_annotations.gd",
		"postprocess/onready_order": "res://cases/postprocess/onready_order.gd",
		"postprocess/annotation_lines": "res://cases/postprocess/annotation_lines.gd",
		"postprocess/export_annotations": "res://cases/postprocess/export_annotations.gd",
		"postprocess/annotation_arguments": "res://cases/postprocess/annotation_arguments.gd",
		"postprocess/removed_lines": "res://cases/postprocess/removed_lines.gd",
		"postprocess/regex_filter": "res://cases/postprocess/regex_filter.gd",
		"postprocess/encoded_strings": "res://cases/postprocess/encoded_strings.gd",
		"postprocess/inline_constants": "res://cases/postprocess/inline_constants.gd",
		"postprocess/inline_enums": "res://cases/postprocess/inline_enums.gd",
		"resources/multiline_strings": "res://cases/resources/multiline_strings.gd",
		"resources/animation_paths": "res://cases/resources/animation_paths.gd",
		"resources/track_types": "res://cases/resources/track_types.gd",
		"resources/advance_expression": "res://cases/resources/advance_expression.gd",
		"resources/method_keys": "res://cases/resources/method_keys.gd",
		"resources/property_paths": "res://cases/resources/property_paths.gd",
		"resources/builtin_scripts": "res://cases/resources/builtin_scripts.gd",
		"resources/dependencies": "res://cases/resources/dependencies.gd",
		"export/settings_applied": "res://cases/export/settings_applied.gd",
		"export/autoloads": "res://cases/export/autoloads.gd",
		"export/enter_tree": "res://cases/export/enter_tree.gd",
		"export/csv_files": "res://cases/export/csv_files.gd",
		"export/addon_left_out": "res://cases/export/addon_left_out.gd",
		"export/excluded_paths": "res://cases/export/excluded_paths.gd",
		"export/names_in_strings": "res://cases/export/names_in_strings.gd",
		"export/names_by_pattern": "res://cases/export/names_by_pattern.gd",
		"export/names_by_variable": "res://cases/export/names_by_variable.gd",
		"export/names_in_scenes": "res://cases/export/names_in_scenes.gd",
		"export/kept_names": "res://cases/export/kept_names.gd",
		"export/checked_autoloads": "res://cases/export/checked_autoloads.gd",
		"files/renamed_files": "res://cases/files/renamed_files.gd",
		"files/renamed_imports": "res://cases/files/renamed_imports.gd",
	}
	for case_name in cases:
		var result : String = await run(cases[case_name])
		print("[CASE] ", "PASS" if result == "ok" else "FAIL", " | ", case_name, " | ", result)
	print("[DONE] ", cases.size())
	get_tree().quit()

func run(path : String) -> String:
	var script = load(path)
	if script == null or not script.can_instantiate():
		return "does not compile"
	var subject = script.new()
	if subject is Node:
		add_child(subject)
	var result = await subject.run_case()
	if subject is Node:
		subject.queue_free()
	if result == null or str(result).is_empty():
		return "stopped by an error"
	return str(result)
