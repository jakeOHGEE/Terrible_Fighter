extends SceneTree
## Seals a release. Run by tools/release.bat after it exports game.pck:
##   godot --headless --path . -s res://tools/make_release.gd -- <folder with game.pck>
## Writes latest.json (version, engine, size, SHA-256 of game.pck) and latest.sig (the seal:
## an RSA signature of latest.json made with your private key).
const UpdateStore := preload("res://updater/UpdateStore.gd")

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 1:
		printerr("usage: -- <folder with game.pck>")
		quit(1)
		return
	var out: String = args[0].replace("\\", "/")
	var dir: String = OS.get_environment("TF_KEY_DIR")
	if dir == "":
		dir = OS.get_environment("USERPROFILE").replace("\\", "/") + "/OneDrive/Documents/key"
	var key: CryptoKey = CryptoKey.new()
	if key.load(dir + "/private.key") != OK:
		printerr("No private key at ", dir, "/private.key - run tools/make_keys.gd first.")
		quit(1)
		return
	var pub: CryptoKey = UpdateStore.public_key()
	if pub == null:
		printerr("updater/BuildInfo.gd has no PUBLIC_KEY - run tools/make_keys.gd first.")
		quit(1)
		return
	var pck: String = out + "/game.pck"
	var f: FileAccess = FileAccess.open(pck, FileAccess.READ)
	if f == null:
		printerr("No game.pck in ", out)
		quit(1)
		return
	var size: int = f.get_length()
	f.close()
	var manifest: String = JSON.stringify({
		"version": UpdateStore.build_version(),
		"engine": UpdateStore.engine_version(),
		"size": size,
		"sha256": UpdateStore.file_sha256(pck),
	})
	var mb: PackedByteArray = manifest.to_utf8_buffer()
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(mb)
	var sig: String = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, h.finish(), key))
	# Self-check: the game's own public key must accept this seal (catches a key mix-up).
	if not UpdateStore.seal_ok(mb, sig, pub):
		printerr("The seal doesn't match the public key in BuildInfo.gd - wrong private key?")
		quit(1)
		return
	var mf: FileAccess = FileAccess.open(out + "/latest.json", FileAccess.WRITE)
	mf.store_buffer(mb)
	mf.close()
	var sf: FileAccess = FileAccess.open(out + "/latest.sig", FileAccess.WRITE)
	sf.store_string(sig)
	sf.close()
	print("Sealed ", UpdateStore.build_version(), ": ", out, "/latest.json + latest.sig (", size, " bytes of game data)")
	quit()
