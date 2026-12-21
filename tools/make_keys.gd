extends SceneTree
## Run ONCE, on your own PC, to create the update seal:
##   godot --headless --path . -s res://tools/make_keys.gd
## - Private key (the seal): %USERPROFILE%\OneDrive\Documents\key\private.key  - outside the
##   repo. Never commit, share or upload it. Back it up (USB stick / password manager).
## - Public key (checks the seal): written into updater/BuildInfo.gd, which IS committed and
##   goes into every build.
## Refuses to run if a private key already exists, so you can't overwrite your seal by accident.

func _init() -> void:
	var dir: String = OS.get_environment("TF_KEY_DIR")
	if dir == "":
		dir = OS.get_environment("USERPROFILE").replace("\\", "/") + "/OneDrive/Documents/key"
	var priv_path: String = dir + "/private.key"
	if FileAccess.file_exists(priv_path):
		printerr("A private key already exists at ", priv_path, " - not making a new one.")
		printerr("(If you really lost it, move that file away first. Players then need a new exe once.)")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(dir)
	var key: CryptoKey = Crypto.new().generate_rsa(2048)
	if key.save(priv_path) != OK:
		printerr("Couldn't write ", priv_path)
		quit(1)
		return
	var pub: String = key.save_to_string(true).strip_edges()
	var info_path: String = ProjectSettings.globalize_path("res://updater/BuildInfo.gd")
	var src: String = FileAccess.get_file_as_string(info_path)
	var lines: PackedStringArray = src.split("\n")
	for i: int in lines.size():
		if lines[i].begins_with("const PUBLIC_KEY"):
			lines[i] = "const PUBLIC_KEY: String = \"\"\"%s\"\"\"" % pub
	var f: FileAccess = FileAccess.open(info_path, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("Seal created.")
	print("  Private key (keep secret, back it up): ", priv_path)
	print("  Public key written into updater/BuildInfo.gd - commit and push that file.")
	quit()
