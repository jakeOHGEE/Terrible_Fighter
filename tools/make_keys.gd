extends SceneTree
## Run ONCE, on your own PC, to create your update seal:
##   godot --headless --path . -s res://tools/make_keys.gd              the game's main key
##   godot --headless --path . -s res://tools/make_keys.gd -- extra     a key for one more person
## - Private key (the seal): %USERPROFILE%\OneDrive\Documents\key\private.key, or the folder in
##   TF_KEY_DIR - outside the repo. Never commit, share or upload it. Back it up (USB stick /
##   password manager).
## - Public key (checks the seal): written into updater/BuildInfo.gd, which IS committed and
##   goes into every build. "extra" adds to EXTRA_PUBLIC_KEYS and leaves the main key alone.
## Players need the new full game once before a new key works: the exe decides which keys it trusts.
## Refuses to run if a private key already exists there, or if it would replace a main key that is
## already set (every player's game would stop updating).

const INFO: String = "res://updater/BuildInfo.gd"
const EXTRA_START: String = "const EXTRA_PUBLIC_KEYS: Array[String] = [\n"


func _init() -> void:
	quit(0 if _make(OS.get_cmdline_user_args().has("extra")) else 1)


func _make(extra: bool) -> bool:
	var info_path: String = ProjectSettings.globalize_path(INFO)
	var src: String = FileAccess.get_file_as_string(info_path)
	if extra and not src.contains(EXTRA_START):
		printerr("No EXTRA_PUBLIC_KEYS list in BuildInfo.gd")
		return false
	if not extra and not src.contains("const PUBLIC_KEY: String = \"\"\n"):
		printerr("BuildInfo.gd already has a main key. For one more person use: -- extra")
		printerr("(If the main key is really lost, set PUBLIC_KEY to \"\" first. Players then need a new exe once.)")
		return false
	var dir: String = OS.get_environment("TF_KEY_DIR")
	if dir == "":
		dir = OS.get_environment("USERPROFILE").replace("\\", "/") + "/OneDrive/Documents/key"
	var priv_path: String = dir + "/private.key"
	if FileAccess.file_exists(priv_path):
		printerr("A private key already exists at ", priv_path, " - not making a new one.")
		return false
	DirAccess.make_dir_recursive_absolute(dir)
	var key: CryptoKey = Crypto.new().generate_rsa(2048)
	if key.save(priv_path) != OK:
		printerr("Couldn't write ", priv_path)
		return false
	var pub: String = "\"\"\"%s\"\"\"" % key.save_to_string(true).strip_edges()
	if extra:
		src = src.replace(EXTRA_START, EXTRA_START + pub + ",\n")
	else:
		src = src.replace("const PUBLIC_KEY: String = \"\"\n", "const PUBLIC_KEY: String = %s\n" % pub)
	var f: FileAccess = FileAccess.open(info_path, FileAccess.WRITE)
	f.store_string(src)
	f.close()
	print("Seal created.")
	print("  Private key (keep secret, back it up): ", priv_path)
	print("  Public key written into updater/BuildInfo.gd - commit and push that file.")
	return true
