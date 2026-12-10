extends RefCounted

## With Rename Files on, which the configurations with the feature "renamed" have unless they have
## "paths_kept" too, the scripts, scenes and resources are exported under other names, and what names them
## by their path finds them there: preload() and load(), also of a path relative to the script, extends,
## the scenes that use them, a class_name, a uid, and a path that a scene gives. A script of an addon
## stays in res://addons, where Godot leaves out its warnings. A file whose path is built, or that a data
## file names, keeps its name.

const FrTarget := preload("res://cases/files/data/fr_target.gd")
const FrRelative := preload("data/fr_relative.gd")
const FrAddon := preload("res://addons/fr_addon/fr_addon.gd")
const FrSecret := preload("res://cases/files/secret/fr_secret.gd")
const FrColored := preload("res://cases/files/colored/fr_colored.gd")
const FrUnnamed := preload("res://cases/files/unnamed/fr_unnamed.gd")

func run_case() -> String:
	if FrTarget.new().fr_value() != 1:
		return "a preloaded path"
	if FrAddon.new().fr_value() != 5:
		return "a script of an addon"
	if FrColored.new().fr_value() != 7 or FrUnnamed.new().fr_value() != 8:
		return "a script in a folder with a color, or one that a file which is not exported names"
	if FrSecret.new().fr_value() != 6:
		return "a script in a folder that is encrypted"
	var secret_image : Texture2D = load("res://cases/files/secret/fr_secret.svg")
	if secret_image == null or secret_image.get_width() != 18:
		return "an image in a folder that is encrypted"
	if FrRelative.new().fr_value() != 2:
		return "a preloaded path relative to the script, or one it extends"
	var scene : Node = load("res://cases/files/data/fr_scene.tscn").instantiate()
	var value : int = scene.fr_value()
	var next : String = scene.fr_next
	scene.free()
	if value != 3:
		return "a scene, its script and the scene it instances"
	if !(load(next) is PackedScene):
		return "a path that a scene gives"
	if FrClassTarget.new().fr_value() != 4:
		return "a class_name"
	if !(load("uid://bgdmfrscene01") is PackedScene):
		return "a uid"
	var built : Resource = load("res://cases/files/built/fr_item_" + str(1) + ".tres")
	if built == null or built.resource_name != "fr_item_1":
		return "a path that is built"
	var named : Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cases/files/data/fr_paths.json"))
	var from_data : Resource = load(named["item"])
	if from_data == null or from_data.resource_name != "fr_from_data":
		return "a path that a data file names"
	if !OS.has_feature("renamed") or OS.has_feature("paths_kept"):
		return "ok"
	# The paths of the source, built so that they are not renamed, nor taken for the name of a file
	var target : Script = FrTarget
	if target.resource_path.begins_with(_source("cases/")) or ResourceLoader.exists(_source("cases/files/data/fr_target", "gd")):
		return "a script keeps its path"
	# What only the editor goes by, or what the game cannot read, keeps no path
	var colored : Script = FrColored
	if colored.resource_path.begins_with(_source("cases/")):
		return "a script in a folder that has a color in the editor keeps its path"
	var unnamed : Script = FrUnnamed
	if unnamed.resource_path.begins_with(_source("cases/")):
		return "a script that a data file names which is not exported keeps its path"
	# What an encryption filter of the preset names by its folder is only encrypted under its own path
	var secret : Script = FrSecret
	if secret.resource_path.begins_with(_source("cases/files/secret/")) != OS.has_feature("encrypted_folder"):
		return "a script in a folder that is encrypted: " + ("keeps its path" if !OS.has_feature("encrypted_folder") else "does not keep its path")
	if secret_image.resource_path.begins_with(_source("cases/files/secret/")) != OS.has_feature("encrypted_folder"):
		return "an image in a folder that is encrypted: " + ("keeps its path" if !OS.has_feature("encrypted_folder") else "does not keep its path")
	var addon : Script = FrAddon
	if !addon.resource_path.begins_with(_source("addons/")) or addon.resource_path.begins_with(_source("addons/fr_addon/")):
		return "a script of an addon leaves the folder of addons, or keeps its path"
	if ResourceLoader.exists(_source("cases/files/data/fr_scene", "tscn")) or ResourceLoader.exists(_source("cases/files/data/fr_uid", "tscn")):
		return "a scene keeps its path"
	if !ResourceLoader.exists(_source("cases/files/built/fr_item_2", "tres")) or !ResourceLoader.exists(_source("cases/files/data/fr_from_data", "tres")):
		return "a file whose path is built or named by data does not keep it"
	return "ok"

func _source(path : String, extension : String = "") -> String:
	return "res:/" + "/" + path + ("." + extension if extension else "")
