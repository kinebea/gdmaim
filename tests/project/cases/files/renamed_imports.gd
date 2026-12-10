extends RefCounted

## With Rename Imported Files on, which the configurations with the feature "renamed" have unless they
## have "paths_kept" too, images, models and other imported files are exported under other names, as are
## the files Godot imported them to, and what names them by their path finds them there: preload() and
## load(), a scene that uses them, and a uid. A file keeps its path when a path is built that begins like
## its own, when an imported scene uses it, when a resource names the file it was imported to, or when
## a string is the name of a file of its folder, which may be put together with that folder.

const FrIcon := preload("res://cases/files/assets/fr_icon.svg")

func run_case() -> String:
	var icon : Texture2D = FrIcon
	if icon == null or icon.get_width() != 16:
		return "a preloaded image"
	var sprite : Sprite2D = load("res://cases/files/data/fr_sprite.tscn").instantiate()
	var texture : Texture2D = sprite.texture
	sprite.free()
	if texture == null or texture.get_width() != 16:
		return "an image that a scene uses"
	if !(load("uid://bgdmfricon001") is Texture2D):
		return "the uid of an image"
	var model : Node = load("res://cases/files/assets/fr_model.gltf").instantiate()
	var meshes : Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	var material : BaseMaterial3D = meshes[0].mesh.surface_get_material(0) if meshes.size() == 1 else null
	var albedo : Texture2D = material.albedo_texture if material else null
	model.free()
	if albedo == null or albedo.get_width() != 4:
		return "an imported scene and the image it uses"
	var built : Texture2D = load("res://cases/files/kept_assets/fr_kept_" + str(1) + ".svg")
	if built == null or built.get_width() != 8:
		return "an image whose path is built"
	# An image compressed for the graphics card is imported once for each kind of them, of which the
	# export has the one of its platform alone
	var compressed : Texture2D = load("res://cases/files/assets/fr_vram.png")
	if compressed == null or compressed.get_width() != 8:
		return "an image compressed for the graphics card"
	var imported := ConfigFile.new()
	imported.load(compressed.resource_path + ".import")
	if !imported.has_section_key("remap", "path.s3tc") or imported.has_section_key("remap", "path.etc2"):
		return "the kinds of a compressed image that are exported: " + str(imported.get_section_keys("remap"))
	if !FileAccess.file_exists(imported.get_value("remap", "path.s3tc")):
		return "the file a compressed image was imported to"
	var first : Texture2D = load("res://cases/files/named_assets/fr_named_1.svg")
	var second : Texture2D = load(first.resource_path.get_base_dir().path_join("fr_named_2.svg"))
	if second == null or second.get_width() != 14:
		return "an image next to another one, found by its name"
	if ProjectSettings.get_setting("application/config/use_hidden_project_data_directory", true):
		var direct : Texture2D = load("res://cases/files/data/fr_direct.tres")
		if direct == null or direct.get_width() != 12:
			return "a resource that names the file an image was imported to"
	if !OS.has_feature("renamed") or OS.has_feature("paths_kept"):
		return "ok"
	# The paths of the source, built so that they are not renamed, nor taken for the name of a file
	if icon.resource_path.begins_with(_source("cases/")) or ResourceLoader.exists(_source("cases/files/assets/fr_icon", "svg")):
		return "an image keeps its path"
	if ResourceLoader.exists(_source("cases/files/assets/fr_model", "gltf")):
		return "an imported scene keeps its path"
	for file in DirAccess.get_files_at(_source(".godot/imported")):
		if file.contains("fr_icon") or file.contains("fr_model"):
			return "the file something was imported to keeps its name: " + file
	if !ResourceLoader.exists(_source("cases/files/kept_assets/fr_kept_2", "svg")):
		return "an image whose path may be built does not keep it"
	if !ResourceLoader.exists(_source("cases/files/assets/fr_dep", "png")):
		return "an image that an imported scene uses does not keep its path"
	return "ok"

func _source(path : String, extension : String = "") -> String:
	return "res:/" + "/" + path + ("." + extension if extension else "")
