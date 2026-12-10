![Icon](logo.png)

# GDMaim

A plugin for the [Godot Engine] which obfuscates all GDScripts when exporting a project, resulting in increased difficulty of successful reverse engineering.


[![Godot Engine 4.3](https://img.shields.io/badge/Godot_Engine-4.x-blue)](https://godotengine.org/)
[![MIT License](https://img.shields.io/badge/license-MIT-blue)](LICENSE.md)

## Related Post Topic
> [!NOTE]
> It may contain spelling errors and misunderstandings.
* Video: [Introduction to GDMaim - 2026](https://youtu.be/EALLt06l5Bo)
* Video: [GDMaim Best Settings for Debug / Release](https://youtu.be/DAJvBBrVNyA)
* Video: [Fix Load / Save Resources using GDMaim - Godot](https://youtu.be/W9FD6h1VpFs) (In Runtime, for Exported projects - Issue [#157](https://github.com/cherriesandmochi/gdmaim/issues/157)) 
* [GDMaim - 2026](https://ko-fi.com/post/GDMaim-A2A424RY4Y)


## Table of contents

- [Why does this exist?](#why-does-this-exist)
	- [Vulnerability of GDScripts](#vulnerability-of-gdscripts)
	- [Obfuscation](#obfuscation)
	- [Example](#example)
- [Installation](#installation-)
- [Configuration](#configuration-)
- [Usage](#usage-)
	- [Source map viewer](#source-map-viewer)
	- [Export template feature tags](#export-template-feature-tags)
	- [Preprocessor hints](#preprocessor-hints)
	- [Custom Ignore Tokens](#custom-ignore-tokens)
- [Limitations and caveats](#limitations-and-caveats-)
- [Stability](#stability-)
- [External Libraries](#external-libraries-)
- [Issues](#issues-)
- [Troubleshooting](#troubleshooting-)
- [Roadmap](#roadmap-)
- [License](#license-)

## Why does this exist?

### Vulnerability of GDScripts

GDScripts are stored as is when exporting a project, which makes it very easy for anyone to gain full access to the original source code, using tools like [gdsdecomp](https://github.com/bruvzg/gdsdecomp). Godot does have built-in [encryption](https://docs.godotengine.org/en/stable/engine_details/development/compiling/compiling_with_script_encryption_key.html), but that will only deter people who don't know about [gdke](https://github.com/pozm/gdke), which extracts the encryption key from the executable.

Thus, it's very easy for people to get the entire GDScript source code of any exported project.
This also means that writing cheats for multiplayer games becomes a lot easier, which includes finding and taking advantage of vulnerabilities in server-authoritative code.

### Obfuscation

This plugin tries to make reverse engineering harder by [obfuscating](https://en.wikipedia.org/wiki/Obfuscation_(software)) the source code of all exported scripts.
Since only the exported 'pck' file gets processed, obfuscation is non-destructive to the project itself. It among other things, generates random names for identifiers, hardcodes enum and constant values and strips out comments and empty lines.

It does of course not make reverse engineering impossible, but will act as a way greater barrier than just encryption for example, which can be easily bypassed by just downloading a publicly available tool.

### Example

Source code(left), obfuscated code(right)

<img src='docs/images/example1.png' width='800'>

## Installation [↑](#table-of-contents)

> Note: Requires Godot 4.5+. GDMaim is updated based on the latest versions of the Godot Engine, older Godot Engine versions might require an older version of GDMaim, but keep in mind that bug fixes are always included in the most recent versions.

1. Download a [release build](https://github.com/cherriesandmochi/gdmaim/releases) or the latest [main branch](https://github.com/cherriesandmochi/gdmaim/archive/refs/heads/main.zip).
2. Extract the zip file and copy `addons/gdmaim` to the project's `res://addons` directory.
3. Go to `Project` -> `Project Settings` -> `Plugins` and enable GDMaim

## Configuration [↑](#table-of-contents)

To configure this plugin, open the GDMaim dock on the bottom left, right next to the file dock.

<img src='docs/images/configuration_window.png' width='330'>

### Obfuscation

`Enable Obfuscation`: If enabled, obfuscate scripts. Does _not_ affect post-processing: with this turned off, names are kept, while comments, feature filters, the export mode and everything else under Post Processing still apply. To export without GDMaim altogether, add the feature tag `no_gdmaim` to the export preset.

`Obfuscate Exports Vars`: If enabled, obfuscate export vars.
> Note: Requires all resources which modify export vars to be saved as '.tres' files.

`Keep Warned Names`: If enabled, which it is by default, a member keeps its name when GDMaim finds something that would no longer find it once renamed, like `get("speed")`, instead of warning about it. See [Preprocessor hints](#preprocessor-hints) for what it looks for. The export prints each name it keeps.

`Rename Files`: If enabled, which it is by default, the scripts, scenes and resources saved as text (`.gd`, `.tscn`, `.tres`, `.gdshader`) are exported under random names, all in `res://`, so that neither their names nor the folders they are in tell what they are. Those of addons stay in `res://addons`, where Godot leaves out the warnings of their scripts, and so do those of any other folder that the project settings give rules for warnings (`Directory Rules`): `res://enemies/goblin/goblin.tscn` becomes `res://__k8qz3m0fhs2la7xe.tscn`. The paths that name them are changed along with them:

- in scripts, strings that are the path of such a file, as in `preload("res://enemies/goblin/goblin.tscn")` or `load("res://ui/menu.tscn")`, and a path that `preload()` or `extends` is given relative to the script, as in `preload("goblin.gd")`
- in scenes and resources, the files they use, and a string that is the path of such a file, as an `@export_file` set in a scene
- a uid that a script gives or that a scene names a file with, which gives way to the path, the scripts with a `class_name`, and the source map, which leads a log back to the paths of the source

A file keeps its path when GDMaim cannot change all that finds it by that path:

- the project settings name it, as an autoload, the main scene or a theme. The settings that only the editor goes by are left out of this, as the colors of folders and the warnings of scripts
- a data file names it (`.json`, `.cfg`, `.ini`, `.txt`, `.csv`, `.xml`, `.yaml`), or the settings of an import do, as the fallbacks of a font. Only a data file that is exported counts, which the game gets to read: a JSON file, or one that the export preset includes (`Filters to export non-resource files/folders`), and no hidden one, as `.gutconfig.json`
- a script builds its path: every file whose path begins with a string that is put together with something else keeps its path, as with `"res://levels/" + name` or `"res://levels/level_%d.tscn" % number`. The same goes for a string that names a folder, as in `DirAccess.open("res://levels")`. A string that is no more than `res://` is not followed.
- a script has a string that is the name of a file of its folder, as `"layer_visible.png"`, or the end of its path, as `"icons/layer_visible.png"`: such a name may be put together with the folder of another file, as in `texture.resource_path.get_base_dir().path_join("layer_visible.png")`, so every file of that folder keeps its path
- the pack is encrypted (`Encrypt Exported PCK` of the export preset) and the filters for the files to encrypt would treat it otherwise under its new path, as `res://secret/*` does a file of that folder: Godot encrypts by the path a file is written under, so such a file keeps the one the filters are written for. A filter that goes by the kind of file, as `*.gd`, changes nothing for it
- with Godot 4.7 and later, the script has a `class_name`: an export of those versions keeps the classes of the scripts it finds by the paths of the source alone. The names of the classes still get renamed.

The export prints each file a data file names, and each beginning of paths that keeps some, with the number of files it keeps:

```
GDMaim - res://world/level_loader.gd:12: "res://levels/level_" may begin the path of 14 files, which keep their paths.
GDMaim - res://data/items.json:40: "res://items/sword.tres" keeps its path, as this names it.
GDMaim - res://ui/layer_button.gd:180: "layer_visible.png" is the name of a file of res://assets/graphics/layers, whose 9 files keep their paths.
```

A path that is built some other way, as from a list of folders that `DirAccess` reads, finds nothing once the files have other paths: such files have to be named in a data file, or the setting turned off. So does a script that works with the name of a file, as in `path.get_file().get_basename()`, which gets the random name. Scenes and resources saved as binary files (`.scn`, `.res`) keep their paths. Without `Enable Obfuscation`, or with `Exclude Resources`, no file gets another path.

`Rename Imported Files`: If enabled, which it is by default, `Rename Files` goes for the files Godot imports as well, as images, sounds, fonts and models: `res://enemies/goblin/goblin.png` becomes `res://__q0zr81mxw2cy5nfa.png`, and the file Godot imported it to, which has its name too, as `goblin.png-0f3a….ctex`, gets a random name in the same way. What names such a file by its path is changed as described above, and it keeps its path for the same reasons, and for two more:

- an imported file uses it, as a model the images next to it, or an image put together from others: what Godot imported names it where GDMaim cannot change it
- a scene, a resource or a script names the file it was imported to, as a `load_path` in `res://.godot/imported`

```
GDMaim - res://models/goblin.glb:1: "res://models/goblin_skin.png" keeps its path, as this names it.
GDMaim - res://ui/menu.tscn:9: "res://ui/logo.png" keeps its path, as this names the file it was imported to.
```

A file imported to files of its own, as a CSV file to its translations, and one that is kept as it is (`Keep File`), are exported the way Godot does.

`Shuffle Top-Level Declarations`: Shuffles the line positions of top-level declarations, such as variables, functions and classes.

`Inline Constants`: If enabled, the value of a constant is put where its name is used, so that nothing tells any more that those places have to do with each other.

```js
const MAX_SPEED : float = 300

func is_too_fast(speed : float) -> bool:
	return speed > MAX_SPEED
```
=>
```js
const __wVbT:float=300
func __Uk3n(__mY1q:float)->bool:
	return __mY1q>300.0
```

This is done for a constant whose value is written as a bool, a number, a String, a Color or a Vector2, Vector3 or Vector4, with or without an `i`. GDMaim tells the members of classes apart by their name alone, across the whole project: the constant of a class therefore has to be the only member of its name, and is replaced where its name stands by itself, or after `self` or the `class_name` of its script. A constant of a function is replaced wherever it is used. With `Encode Strings`, a string that got put in place of a constant is encoded like any other. A string which is obfuscated by a hint where the constant is declared is not put in its place.

The constants stay declared, as something may use them which is not replaced: a use GDMaim cannot be sure of, a string that names the constant, a scene.

`Inline Enums`: If enabled, the value of a key of an enum is put where the key is used: `State.RUN` becomes `1`. The enum has to be the only member of its name in the project, and a key is replaced where it follows the name of its enum. The keys of an enum without a name are treated like constants. The value of a key has to be written as a whole number, or counted on from one that is: a key whose value is worked out, like `1 << 3`, stays as it is, as do the keys after it up to the next number.

The enums stay declared, as they may be used as a type or for their keys. A whole number is then written where an enum is expected, which GDScript warns about but takes. If the warning `Int As Enum Without Cast` is set to `Error` in the project settings, the keys of enums with a name are left as they are, and the export says so.

`Preprocessor prefix`: The prefix to use for preprocessor hints.

### Post Processing

`Strip Comments`: If enabled, remove all comments.

`Strip Empty Lines`: If enabled, any line without code will be removed.

`Strip Extraneous Spacing`: If enabled, spaces and tabs that are not required, get removed.

`Strip Editor Annotations`: If enabled, annotations used exclusively by the editor will be removed, like `@export_group`, `@icon`, `@tool` and `@warning_ignore`, and `@export_tool_button` along with `@tool`, as only a tool script may have one. `@export` on a variable is kept, because it also decides what `duplicate()`, local-to-scene resources and `ResourceSaver` copy.

`Strip Static Typing`: Removes the types of variables, parameters and return values. Exported variables keep their type, which `@export` relies on. A whole number that a `float` is declared with is written as one, like `var speed=2.0` for `var speed : float = 2`. Without its type, the variable does not turn whole numbers it is given later on into a `float` any more.

`Strip Sequential New Lines`: If enabled, arrays, dictionaries and argument lists that are spread over several lines are put on one line.

`Initialize Stripped Typed Variables`: Complement of `Strip Static Typing`. A variable of a built-in type that has no value is given the one its type starts out with, like `var count=0` for `var count : int`. A variable without a value whose type might be an enum keeps its type instead, as it would start out as `null` and not as `0` otherwise.

`Strip Lines Matching RegEx`: If enabled, any statement that begins on a line matching the regular expression will be removed. The expression is applied to the line as it is written in the source code, including its comment.

`Process Feature Filters`: If enabled, process automatic filtering of code, based on export template feature tags. For more information, see [feature filters](#preprocessor-hints).

`Export Mode`: Defines the final format in which the scripts will be exported. This has the same function as the script export option from the editor, allowing to choose between plain text, binary tokens or compressed binary tokens.

`Encode Strings`: If enabled, the strings of scripts are exported Base64 encoded and get decoded when the game runs: `"Game over"` becomes `Marshalls.base64_to_utf8("R2FtZSBvdmVy")`. Their text then does not show to someone who searches the exported scripts. This is no encryption, as anyone who reads the scripts can decode them, and decoding takes time whenever the line runs. Strings that have to be constants stay as they are: the ones in constants, annotations and the lines after them, `match` patterns, function signatures, `preload()` and `assert()`, as do `&"StringName"`, `^"NodePath"`, raw strings and strings over several lines. To keep the strings of a line or of a section as they are, see `##PLAIN_STRINGS`.

`Check Exported Scripts`: If enabled, every script of the exported pack is loaded once the export is done, and the ones that do not compile are reported, with the line and the names of the source code. This finds what obfuscation or post-processing broke before the game is run. A script that only fails because it needs one of those is counted, and not reported on its own. Only what is in the pack is checked: a script that needs a file which is not exported, as an editor plugin may, is reported as it would fail in the game. It takes another start of Godot, runs the static initializers of the scripts and `_init()` of the autoloads, and is only done for exports which write a pack file, next to the game or on its own.

### Name Generator

`Prefix`: Sets the prefix to use for all generated names.

`Character List`: A list of characters the name generator is allowed to use.

`Target Name Length`: The length of names the generator will try to target. The length does _not_ include the prefix.

`Seed`: The seed the name generator will use to generate names. A given seed will always produce the same name for every identifier.

> Note: The set value will be ignored, if `Use Dynamic Seed` is enabled.

`Use Dynamic Seed`: If enabled, automatically generate a random seed every time the project is exported.

> Warning: Dynamic seeds will produce unique scripts on each export, which might potentially 'break' delta updates, as used by Steam for example. It also makes debugging harder.

### Source Mapping

`Output Path`: The path where source maps will automatically be saved to upon export.

`Max Files`: The maximum amount of saved source maps. When the limit has been reached, replace the oldest one.

`Compress`: If true, compress the source maps before export to take up less space.

`Inject Name`: If true, searches for the first enabled autoload during export and inserts a print statement into its `_enter_tree` method(or creates a new one if it does not exist). The print statement contains the filename of the associated source map that got generated during the export of that build.

### Exclusion

`Path` : Files/Folders to prevent their obfuscation, the paths must be separated by ";". Paths start at `res://`, which gets added if left out. A file can be given with or without its extension.
> Example: `res://path/to/my_file_1.gd;res://path/to/my_file_2;res://path/to/my_exclude_folder`

`Exclude Resources`: If enabled, scenes and resources are exported as they are, without renaming anything in them.

`Custom Tokens File`: If enabled, the names listed in `res://addons/gdmaim/user/ignore_tokens.txt`, one per line, are never renamed.

`Custom Tokens as regex`: If enabled, each line of that file is a regular expression instead. A name is kept if the expression matches any part of it, so use `^` and `$` to match whole names.

## Usage [↑](#table-of-contents)

> Please read [limitations and caveats](#limitations-and-caveats-) to make sure your project can export properly.

While enabled, GDMaim automatically obfuscates scripts and resources during export.
As mentioned earlier, the obfuscation only affects the exported '.pck' file, but as always, make sure to use version control.

### Source map viewer

During export, a source map for the current build will be generated and saved. By default `Max Files` is set to only keep the 10 latest files, so every time you actually release a build, make sure to copy the associated source map somewhere safe.

__Debugging using source maps__

<img src='docs/images/locate_source_map_viewer.png' width='200'>

Open the source map viewer by navigating to the GDMaim dock and selecting `View Source Map`. Next, open the source map you want to view.

On the left side you will find a file tree, containing all exported scripts. Double-clicking on one will open it.

Once a script has been opened, both the source and exported code will be shown. By selecting a line in either code, you can get the equivalent line in the other code.

<img src='docs/images/source_map_viewer.png' width='1000'>

__Translating a log__

The log of an exported game names the functions and the lines of the exported code:

```
SCRIPT ERROR: Invalid call. Nonexistent function 'read_temperature' in base 'Nil'.
   at: __x0Fx5VxOZZDtj8dqox0ZLUBVolIgVw.__TviF1c7oCREz8R8KG2pS4TyYA9MJbF (res://engine.gd:10)
```

To read it with the names and the lines of your source code, have it translated with the source map of that build. In the source map viewer, open that source map and paste the log into the tab `Log` at the bottom. The translated log shows next to it, and clicking on a line of it that names a script opens that script on that line.

The same from the command line, run from the folder of your project:

```
godot --headless --path . -s res://addons/gdmaim/util/translate_log.gd -- game.log --out=game.source.log
```

```
SCRIPT ERROR: Invalid call. Nonexistent function 'read_temperature' in base 'Nil'.
   at: Engine_part.heat_up (res://engine.gd:14)
```

The source map is the one the log names when the game starts (see `Inject Name`), looked for in the `Output Path` of the source maps. Use `--map=<source map>` to name another one. Without `--out`, the translated log is printed.

Every word of the log that is a generated name gets replaced. With a short `Target Name Length` and no `Prefix`, this may also happen to a word that only looks like one.

### Export template feature tags

<img src='docs/images/feature_tags.png' width='500'>

Feature tags allow configuration on per export template basis.

Using `no_gdmaim` as feature tag, will completely disable obfuscation for that specific export template.

> Warning: Do not distribute builds made with `no_gdmain` export templates!

If [`Process Feature Filters`](#post-processing) is enabled, custom feature tags may be used to automatically filter code. See: [feature filters](#preprocessor-hints).

### Preprocessor hints

__Obfuscation__

`##LOCK_SYMBOLS`: Prevents obfuscation of identifiers _declared_ in the current line.

```js
var my_var : int ##LOCK_SYMBOLS
var my_var2 : int
my_var2 = 0 ##LOCK_SYMBOLS
```

=>

```js
var my_var : int ##LOCK_SYMBOLS
var __6vjJ : int
__6vjJ = 0 ##LOCK_SYMBOLS
```

> Note: Globally accessible names are shared with all scripts, which in the above example means that `my_var` declarations will _not_ get obfuscated in _any_ script.

`##OBFUSCATE_STRINGS`: Obfuscates all strings in the same line.

```js
var my_var : int
set("my_var", 1) ##OBFUSCATE_STRINGS
```

=>

```js
var __pQFC : int
set("__pQFC", 1) ##OBFUSCATE_STRINGS
```

When it exports, GDMaim warns about a string that names something which gets renamed, where the string is given as a name to `call()`, `call_deferred()`, `callv()`, `has_method()`, `connect()`, `disconnect()`, `is_connected()`, `emit_signal()`, `has_signal()`, `set_deferred()`, `rpc()`, `rpc_id()`, `tween_property()`, `Callable()` or `Signal()`, or to `get()` and `set()` of the script itself, or of something else when the string is a StringName, as in `node.get(&"speed")`, since it is then hardly ever the key of a Dictionary, unless that something is declared to be a `Dictionary`. The warning names the script and the line:

```
GDMaim - res://player.gd:12: "on_hit" is a name that gets renamed, but not in this string. Add ##OBFUSCATE_STRINGS to the line to have the string renamed as well.
```

A call by a name of Godot, like `call_deferred("queue_free")`, is not warned about, since that name is not renamed.

It also warns about a string given as the value of the key `method`, `property` or `signal` of a Dictionary, as in `{"method": "on_hit"}`, which is likely called or read by that name somewhere else. A hint on that line would rename the keys of the Dictionary as well, so the warning asks for the name to be locked instead:

```
GDMaim - res://player.gd:30: "on_hit" is a name that gets renamed, but not in this string, which is given as the method of a dictionary. Add ##LOCK_SYMBOLS where it is declared to keep its name.
```

When one of those functions is given a name that is not written out, as in `get(property)`, GDMaim looks at the strings of the function the call is in. It warns about a string that is a name which gets renamed, as in `for property in ["speed", "jump"]`, but not about the key of a Dictionary. It also warns about a string put together with something else, as in `"slot_" + kind`, when a name that gets renamed begins or ends with it:

```
GDMaim - res://ui/slots.gd:24: "_slot_" + ... may build the name that get() in the same function is given, but "_slot_armor" and 6 more no longer begin with "_slot_" once renamed. Add ##LOCK_SYMBOLS where they are declared to keep their names.
```

That goes for `get()` and the like of the script itself, of an autoload, as in `Globals.get("scene_" + kind)`, and of something declared to be of a class, as in `holder : Node`. Something else may be a Dictionary, whose `get()` takes a key, so a call on it is warned about only when the name is a StringName, as in `&"speed"`. In the same way `call()`, `callv()` and `call_deferred()` of something else may be those of a Callable, whose arguments are no names, as in `callback.call(value)`, so they only count where the name is written out.

It also warns about a function that reads the names of members from `get_method_list()`, `get_script_method_list()`, `get_property_list()`, `get_script_property_list()`, `get_signal_list()`, `get_script_signal_list()` or `get_script_constant_map()`, and picks some by a part of their name with `begins_with()`, `ends_with()`, `contains()`, `containsn()`, `match()` or `matchn()`, when that part is in a name that gets renamed. The warning goes away once those names are locked:

```
GDMaim - res://net/router.gd:9: begins_with("read_") picks among the names that get_script_method_list() gives, which no longer has "read_packet_from_bytes" once renamed. Add ##LOCK_SYMBOLS where they are declared to keep their names.
```

Such a function may also look for a name it is given, as in `if method.name == method_name` or `method_name == method["name"]`. GDMaim then warns about each call of the function that gives it a string which is a name that gets renamed, in any script:

```
GDMaim - res://util/finder.gd:12: "init_entity" is a name that gets renamed, but not in this string, which find_method() looks for among the names that get_script_method_list() gives. Add ##OBFUSCATE_STRING_PARAMETERS method_name ahead of that function to have the string renamed as well.
```

The same goes for a function that gives a parameter alone to `get()` and the like, as in `func read(property): return get(property)`, when it is called with a string that is a name which gets renamed:

```
GDMaim - res://ui/options.gd:40: "upscale_mode" is a name that gets renamed, but not in this string, which read() gives to get() as the name. Add ##OBFUSCATE_STRING_PARAMETERS property ahead of that function to have the string renamed as well.
```

And for a member given alone to `get()` and the like, as in `Settings.get(setting)` with `@export var setting : StringName`, when a scene or a resource sets it to a name that gets renamed:

```
GDMaim - res://menus/options.tscn:47: "fullscreen" is a name that gets renamed, but not in this value of setting, which get() is given as the name at res://menus/settings_toggle.gd:76. Add ##LOCK_SYMBOLS where it is declared to keep its name.
```

These warnings are what an export with `Keep Warned Names` turned off says. With it on, as it is by default, the names they are about keep their names instead, as if they were locked, and the export prints each one with the first place that would no longer find it:

```
GDMaim - res://player.gd:12: "on_hit" keeps its name, as this would no longer find it once renamed.
```

A string that a hint renames along with the name, as with `##OBFUSCATE_STRINGS` on its line, needs no name kept. A name that is kept stays the same everywhere it is used, see [Shared identifier names](#shared-identifier-names). The guesses about names put together, as in `"slot_" + kind`, may keep a few names that did not need it. Values in scenes and resources saved as binary files (`.scn`, `.res`) are not looked at ahead of the export, so those are still warned about. To have as much renamed as possible, turn the setting off and give each warning the hint it asks for.

`##OBFUSCATE_STRING_PARAMETERS arg_name`: Must be at the beginning of a line and before a function declaration. For all specified _string_ parameters, obfuscate the arguments when the function is called.

```js
##OBFUSCATE_STRING_PARAMETERS name
func custom_set(name : String, value) -> void:
	set(name, value)

var my_var : int
custom_set("my_var", 3)
```

=>

```js
##OBFUSCATE_STRING_PARAMETERS name
func __U5iZ(name : String, value) -> void:
  set(name, value)

var __rEyW : int
__U5iZ("__rEyW", 3)
```

`##OBFUSCATE_STRINGS_SEED arg_number`: 

```js
// In the next example we use OBFUSCATE_STRINGS_SEED preprocessor combined with OBFUSCATE_STRINGS

var my_string : String = "Foo" ##OBFUSCATE_STRINGS ##OBFUSCATE_STRINGS_SEED 1000

# This force use the seed '1000'

// Example
//# In the next example we use OBFUSCATE_STRINGS_SEED preprocessor combined with OBFUSCATE_STRINGS
var my_generic_string : String = "Shared String"
var my_obfuscated_string : String = "Shared String" ##OBFUSCATE_STRINGS

// This force use the seed '1000'
var my_obfuscated_string_by_seed : String = "Shared String" ##OBFUSCATE_STRINGS ##OBFUSCATE_STRINGS_SEED 1000
var other_obfuscated_string : String = "Shared String" ##OBFUSCATE_STRINGS
```

=>


```js
var __m6KE:String="Shared String"
var __nBLL:String="_y342"
var __bLLP:String="_ySlQ" //# String with seed 1000
var __knM3:String="_y342"
```


`##EXCLUDE_FILE`: Prevent obfuscation of the script file and it maintains match compatibility throughout the project for the scripts that can use it. put in wherever you want in your script, as a good practice, place it at the beginning of the file.

```js
##EXCLUDE_FILE
class MyCustomClassNode extends Node

func _ready() -> void:
  print("Hello to a safer world")

# ...
```

`##STRIP_STATIC_TYPED_FILE`: Strip typed definitions in variables, functions and arrays of the files, same behaviour of "Strip Static Typing".

```js
##STRIP_STATIC_TYPED_FILE

class_name MyClass extends Node

var coins_collected : int

func my_func(arg0 : String) -> String:
	return arg0
```

=>

```js
class_name MyClass extends Node

var coins_collected

func my_func(arg0):
	return arg0
```

`##STRIP_STATIC_TYPED_FILE_INITIALIZED`: Same behaviour of "Initialize Stripped Typed Variables".

```js
class_name MyClass extends Node

var coins_collected=0

func my_func(arg0):
	return arg0
```

`##STRIP_STATIC_TYPED_FILE_IGNORE`: This causes the strip static typing functionality in the file to be ignored; as a good practice, place it at the beginning of your file. 


```js
##STRIP_STATIC_TYPED_FILE_IGNORE
class_name MyClass extends Node

# ...
```


`##PRESERVE_ANNOTATION`: This prevents the annotation from being removed from your code.


```js 
@export var do_anything : String ##PRESERVE_ANNOTATION
````
=>

```js
@export var _Jdwiq : String
```

`##START|END_LOCK_SYMBOLS`: This work like LOCK_SYMBOLS as section. You define a section where its functionality begins and ends.
```js
func sweet_function(
	_value: int
) -> void:
	var var_0 : bool = true
	##START_LOCK_SYMBOLS
	var var_1 : int = 123
	var var_2 : String = "Godettes"
	##END_LOCK_SYMBOLS
	var var_3 : Object = null
	_other_func("foo")
````
=>
```js
func __FmtRR(
	__zoTIU:int
):
	var __lsyac=true
	##START_LOCK_SYMBOLS
	var var_1=123
	var var_2="Godettes"
	##END_LOCK_SYMBOLS
	var __9LDyw=null
	__iqfbg("foo")
```

`##START|END_OBFUSCATE_STRINGS`: This work like OBFUSCATE_STRINGS as section. You define a section where its functionality begins and ends.

```js
##START_OBFUSCATE_STRINGS
var some_array_4 = [
"hello world",
"second string",
##END_OBFUSCATE_STRINGS
"third string"] 
```
=>
```js
##START_OBFUSCATE_STRINGS
var __Wel6F=[
"__UizZd",
"__K2tQP",
##END_OBFUSCATE_STRINGS
"third string"]
```

`##PLAIN_STRINGS`: With `Encode Strings`, keeps the strings in the same line as they are. This is for lines that run very often, where decoding a string every time would cost too much.

```js
if Input.is_action_pressed("jump"): ##PLAIN_STRINGS
```

`##START|END_PLAIN_STRINGS`: The same for a section.

```js
func _physics_process(delta : float) -> void:
	##START_PLAIN_STRINGS
	var direction : float = Input.get_axis("move_left", "move_right")
	animation.play("run" if direction else "idle")
	##END_PLAIN_STRINGS
```

__Feature filters__

Feature filters provide a way to dynamically strip out code based on the export template feature tags set. There is currently only one preprocessor hint.

`##FEATURE_FUNC feature_tag`: Must be at the beginning of a line and before a function declaration. Removes the entire implementation of the function if the specified feature tag has not been defined in the current export template.

```js
##FEATURE_FUNC server
func server_func() -> int:
	var x : int = 0
	for i in 10:
		x += 1
	return x
```

=> If the feature tag 'server' has not been defined in the current export template:

```js
##FEATURE_FUNC server
func __Dg8o() -> int:
  printerr("ERROR: illegal call to 'test.__Dg8o'!")
  return 0
```

### Custom Ignore Tokens
You can enter your own tokens to prevent them from being obfuscated. 

Once you have enabled the plugin, you should go to: `res://addons/gdmaim/user/ignore_tokens.txt`

The tokens must be entered as a list.

For example:
```py
# Token List
my_custom_variable_name
my_special_func
my_another_special_func
my_class

# More examples
health_value
show_game_core
start_game
game_over
GamePlayer
UserData
GodotClass
# ...

```

In settings `Custom Token File` must be enabled!

## Limitations and caveats [↑](#table-of-contents)

This section offers solutions to various limitations of this plugin.

### Resource formats

The obfuscator does not yet support parsing and obfuscating binary files.
Thus, if `Obfuscate Exports Vars` is enabled, every custom resource or packed scene containing export vars must be saved as '.tres' and '.tscn', respectively. Packed scenes must also be saved as '.tscn', if they contain signal connections or embedded scripts. As of now, you should probably just avoid binary packed scene files altogether if you want to use this addon.

Since binary files are not supported the script exporting option of the export preset must be kept to text, otherwise GDMaim reports an error and the project is exported without any obfuscation. To export scripts as binary tokens, use the `Export Mode` setting of GDMaim instead.

**Script Export Option**

![image](https://github.com/user-attachments/assets/bd1808b7-f136-4bbc-a8dc-b40187a3b280)

It is still possible to export in the binary token formats via the GDMaim `Export Mode` option, which will override the plain text format after obfuscation has concluded.

### Static typing

In order for the obfuscator to work as well as possible, I recommend heavy use of [static typing](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/static_typing.html). Although this mostly affects just dictionaries at the moment.

__Dictionaries__

The easiest way to access dictionaries without any issues is by using `get` or the `[]` operator.
By default, the obfuscator will treat the `.` operator as property access, and thus potentially obfuscate the specified key by mistake. This can be avoided by statically typing dictionaries, although with a limitation: the dictionary must be a property of the _same_ script (an inner class also has those of the inner classes of the script it extends, read with or without `self.`), a static variable of a named script, a property of an autoload, a property of a `class_name` read through something declared to be of that class (`var fsm : FSM`, then `fsm.states.KEY`; one declared in another script, like a member of the script it extends, counts when every declaration of that name is written with the same class) or a local variable(which includes function parameters). A variable without a type counts as a dictionary as well when it is set to a dictionary, where it is declared or, when it is declared without a type or as a `Variant`, wherever its script sets it, as long as the script never sets it to anything but a dictionary or `null` (`port = {ships = ships}`, then `port.ships`). So does one set to what a function returns which is declared to return a `Dictionary`: a function of the same script, a static function called through a `class_name`, or a function of an autoload called through its name. Likewise one set to a variable or a constant that is declared to be a `Dictionary`, of the same script, of a `class_name` (a static one) or of an autoload, as in `var ui := Style.UI`. What such a function returns is a dictionary as well when it is read straight away, as in `read_dict().KEY`, and so is what a method of an object returns, read straight away or set to a variable, when every method of that name is declared to return a `Dictionary`. A property read from something whose class is not known, as in `other.settings.KEY`, counts too when every declaration of that name is declared to be a `Dictionary` or set to one, as in `var settings := {}`.

```js
class_name Test extends RefCounted

const KEY : int
var prop_dict : Dictionary = { "KEY": 0, }

func read_dict() -> Dictionary:
  return { "KEY": 0, }

func my_func(param_dict : Dictionary = { "KEY": 0, }, any_value : Variant = null) -> void:
  var local_dict : Dictionary = { "KEY": 0, }
  var inferred_dict := { "KEY": 0, }
  var returned_dict := read_dict()
  local_dict.KEY = 1 # valid
  param_dict.KEY = 1 # valid
  prop_dict.KEY = 1 # valid
  inferred_dict.KEY = 1 # valid
  returned_dict.KEY = 1 # valid
  var static_dict := OtherClass.read_static_dict()
  static_dict.KEY = 1 # valid
  var typed_test : Test = Test.new()
  typed_test.prop_dict.KEY = 1 # valid
  read_dict().KEY = 1 # valid
  var method_dict := typed_test.read_dict()
  method_dict.KEY = 1 # valid, unless another method named read_dict is declared to return something else
  Test.new().prop_dict.KEY = 1 # invalid!
  any_value.KEY = 1 # invalid!
  var object_dict := Test.new().read_dict()
  object_dict.KEY = 1 # invalid!
```

GDMaim warns about such a read when it may well be of a dictionary: what it is read from has no type that is known, the name gets renamed, and some script writes that name as the key of a dictionary, as in `{level = 1}` or `{"level": 1}`, or a JSON file of the project has it as a key, as in `catalog.data.level` with `const catalog := preload("res://catalog.json")`. It warns once by name, at the first line that reads it, with how many more lines do. Declaring what it is read from to be of its class, or to be a `Dictionary`, makes the warning go away:

```
GDMaim - res://ui/slot.gd:21 and 4 more lines: .level is read from something of no known type, so it is renamed like a member, though "level" is the key of a dictionary at res://meta/save.gd:12. If that is a dictionary, declare it to be a Dictionary, read the key with ["level"], or add ##LOCK_SYMBOLS where the member is declared to keep its name.
```

###  String identifiers

Some built-in functions use string names as identifiers, which will not work without workarounds.
Most of those functions, however, can be avoided completely.

__Signals__

Using the [`Signal`](https://docs.godotengine.org/en/stable/classes/class_signal.html) class directly requires no further workarounds.

```js
Object.connect() -> Signal.connect()
Object.disconnect() -> Signal.disconnect()
Object.emit_signal() -> Signal.emit()
```

__Calls and RPCs__

Use [`Callables`](https://docs.godotengine.org/en/stable/classes/class_callable.html) instead of calling methods via string names.

```js
Object.call() -> Callable.call()
Object.callv() -> Callable.callv()
Object.call_deferred() -> Callable.call_deferred()
Node.rpc() -> Callable.rpc()
Node.rpc_id() -> Callable.rpc_id()
```

__Set/get__

Because properties cannot be referenced directly, setting and getting requires a bit extra work.

Use either `##OBFUSCATE_STRINGS`:

```js
set("test_var", 0) ##OBFUSCATE_STRINGS
```

...or `##OBFUSCATE_STRING_PARAMETERS` with a wrapper method(recommended):

```js
##OBFUSCATE_STRING_PARAMETERS property
func set_wrapper(property : String, value) -> void:
  set(property, value)

set_wrapper("test_var", 0)
```

### Shared identifier names

Due to the dynamic nature of GDScript, the obfuscator cannot safely assume the script attached to an object. Consequently, all global identifiers, like property and function names for example, will share the same generated symbol name. Therefore, disabling the obfuscation of an identifier, will also do so for every identical identifier _anywhere_ in the project.

> The above limitation also applies to built-in classes, types, functions, etc. An identifier called `current_animation` for example, will _never_ get obfuscated, as `AnimationPlayer.current_animation` already exists.

The same goes for the keys of the dictionaries the engine gives, which are read with a dot from things of no known type: `connection.callable` for each of `get_incoming_connections()`, `now.year` of `Time.get_datetime_dict_from_system()`, `hit.collider` of `intersect_ray()`. A member called `callable` or `year` keeps its name, so those reads still find their keys. The list is `DICTIONARY_KEYS` in `builtins.gd`.

### Animated meshes

When using imported animated meshes in 'tscn' files, animations seem to always get embedded, which may take up a huge amount of space and significantly stall the obfuscation.
To avoid that, save all animations to external files.
This can be done automatically by double-clicking the imported file('.glb' for example) and navigating to `Actions` -> `Set Animation Save Paths`.

<img src='docs/images/animation_save_paths.png' width='300'>

> Note: `Set Animation Save Paths` currently ignores the `-loop`/`-cycle` import hints, so you have to manually set the loop mode for each looped animation.


### Save and Load Custom Resource Types (In runtime of exported games)

If you work with custom resources, you've probably encountered errors like the following:
  * Your variable names do not match in different exported versions.
  * ```@export``` doesn't work if it doesn't have a defined type when it's removed with the ```strip static typed``` function.

#### Solutions:
##### Option 1 (work as Local by File)
* You must use the preprocessor like ```##STRIP_STATIC_TYPED_FILE_IGNORE``` to prevent the deletion of the typing in the file if you are using that function.

##### Option 2 (work as Global by Project)
* In the settings, you must have unchecked ```Strip Static Typing```

In both cases you will need to block the obfuscation of the tokens (Your variables) that you will later recover, for that you can use one of the following options:
* Use the "Custom Ignore Tokens" method.
* Use preprocessors like ```##LOCK_SYMBOLS``` or ```##EXCLUDE_FILE```

###### Aditional Video Guide
* [Fix Load / Save Resources using GDMaim - Godot](https://youtu.be/W9FD6h1VpFs)


## Stability [↑](#table-of-contents)

Developed originaly using Godot 4.2-stable, It is currently updated for the latest stable versions of Godot.

GDMaim manages to successfully export a multiplayer game I have been working on for quite some time now, which currently means ~450 scripts, containing ~43k lines of code.

I also successfully exported the following 4 projects, after doing some minor tweaks:

* [Official Third Person Shooter Demo](https://github.com/godotengine/tps-demo)
* [GDQuest's Third Person Shooter Demo](https://github.com/gdquest-demos/godot-4-3d-third-person-controller/)
* [Official 3D Platformer Demo](https://github.com/godotengine/godot-demo-projects/tree/master/3d/platformer)
* [Godot 4 FPS Prototype](https://github.com/Dodoveloper/godot4-fps-prototype)

## External Libraries [↑](#table-of-contents)
This plugin currently uses **gdbc** to convert scripts to bytecode, you can find the repository at [Github Repository](https://github.com/CodeNameTwister/gdbc)

## Issues [↑](#table-of-contents)

This does of course _not_ mean that there aren't any issues. I believe there are _tons_ of edge cases still left which break obfuscation, but I also do think, that with workarounds, every or most projects should be able to export.

If you have any issues or questions, please feel free to contact me!
You can of course try to fix issues yourself as well, but that would require you to decipher the abomination this plugin's code is.

## Troubleshooting [↑](#table-of-contents)

First, make sure your project respects the [limitations and caveats](#limitations-and-caveats-) of this plugin.

### Debugging obfuscation errors in exported projects

- Run the console version of your exported project or read the logfile to see which scripts and lines contain the errors.
- Use the [source map viewer](#source-map-viewer) to open the source map generated by the failing build and navigate to the errors in the exported code. Or have the logfile [translated](#source-map-viewer), which names the lines of your source code right away.
- Again, make sure the equivalent source code lines adhere to the [limitations and caveats](#limitations-and-caveats-).

### Freezes during export

"Freezing" during export is usually caused by huge '.tres' or '.tscn' files in your project, which take a very long time to obfuscate.
Huge file sizes are usually caused by embedded resources, some of which take up a lot of space when serialized in a text format('.tscn'/'.tres'). To fix that, save all the embedded resources taking up a lot of space(like images and animations) in external _binary_ resource files.

## Roadmap [↑](#table-of-contents)

- [ ] Filename obfuscation
	- [x] Scripts
	- [x] Created resources, saved as text
	- [x] Imported resources
- [x] Converting text resources to binary: Requires obfuscation of binary files or a conversion tool.

## License [↑](#table-of-contents)

GDMaim is MIT-licensed. See [LICENSE.md](LICENSE.md) for details.

[godot engine]: https://godotengine.org/
