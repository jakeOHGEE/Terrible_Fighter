extends SceneTree
## Raises the patch number of VERSION in updater/BuildInfo.gd by one (v0.2.26 -> v0.2.27).
## Run by tools/release.bat before each release.
const UpdateStore := preload("res://updater/UpdateStore.gd")

func _init() -> void:
	var path: String = ProjectSettings.globalize_path("res://updater/BuildInfo.gd")
	var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
	for i: int in lines.size():
		if lines[i].begins_with("const VERSION"):
			var v: Array[int] = UpdateStore.parse_version(lines[i].get_slice("\"", 1))
			if v.is_empty():
				printerr("Can't read the version in BuildInfo.gd")
				quit(1)
				return
			var nv: String = "v%d.%d.%d" % [v[0], v[1], v[2] + 1]
			lines[i] = "const VERSION: String = \"%s\"" % nv
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			f.store_string("\n".join(lines))
			f.close()
			print("Version raised to ", nv)
			quit()
			return
	printerr("No VERSION line in BuildInfo.gd")
	quit(1)
