extends RefCounted
## Where installed updates live and how they are trusted. Shared by the boot step (Boot.gd)
## and the in-game updater (Updater.gd). Nothing in here touches the network.
##
## Layout (user:// = %APPDATA%\Godot\app_userdata\Fight_Game on Windows, always writable):
##   user://updates/state.json         {"good": "v0.2.24", "trying": "", "bad": ["v0.2.25"]}
##   user://updates/v0.2.24/game.pck   the game data
##   user://updates/v0.2.24/latest.json + latest.sig   its sealed manifest (checked again at boot)
##
## The exe is never modified. An update is only used if its manifest carries a valid seal
## (RSA-2048 / SHA-256 signature made with the private key of someone in BuildInfo: PUBLIC_KEY or
## EXTRA_PUBLIC_KEYS) and the pack's SHA-256 matches the manifest.
##
## Careful when adding functions here: an exe keeps ITS copy of this script loaded after an update
## pack replaces the files, so Updater.gd (which comes from the pack) must only call functions that
## players' exes already have, or the update crashes on start-up for them.

const DIR: String = "user://updates"
const STATE_PATH: String = "user://updates/state.json"
const BUILD_INFO_PATH: String = "res://updater/BuildInfo.gd"


## BuildInfo's constants, read fresh (not from the resource cache: the boot step reads the exe's
## copy before an update pack replaces it, and the game must then see the pack's copy).
static func _build_info() -> Dictionary:
	var s: Script = ResourceLoader.load(BUILD_INFO_PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
	return s.get_script_constant_map() if s != null else {}


## The public half of the seal, or null if none was set up (then no update is ever accepted).
static func public_key() -> CryptoKey:
	var pem: String = String(_build_info().get("PUBLIC_KEY", ""))
	if pem.strip_edges() == "":
		return null
	var k: CryptoKey = CryptoKey.new()
	if k.load_from_string(pem, true) != OK:
		return null
	return k


## Everyone whose seal is accepted: the main key and the extra ones.
static func trusted_keys() -> Array[CryptoKey]:
	var out: Array[CryptoKey] = []
	var main: CryptoKey = public_key()
	if main == null:
		return out # updates are off for this build
	out.append(main)
	for pem: String in _build_info().get("EXTRA_PUBLIC_KEYS", []):
		var k: CryptoKey = CryptoKey.new()
		if k.load_from_string(pem, true) == OK:
			out.append(k)
	return out


## The version of the game data running now.
static func build_version() -> String:
	return String(_build_info().get("VERSION", ""))


## Is the seal on `manifest_bytes` genuine? `sig_b64` is the base64 signature. With no `key`, any
## trusted key will do.
static func seal_ok(manifest_bytes: PackedByteArray, sig_b64: String, key: CryptoKey = null) -> bool:
	var keys: Array[CryptoKey] = trusted_keys()
	if key != null:
		keys = [key]
	if keys.is_empty() or manifest_bytes.is_empty() or sig_b64.strip_edges() == "":
		return false
	var sig: PackedByteArray = Marshalls.base64_to_raw(sig_b64.strip_edges())
	if sig.is_empty():
		return false
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(manifest_bytes)
	var digest: PackedByteArray = h.finish()
	for k: CryptoKey in keys:
		if Crypto.new().verify(HashingContext.HASH_SHA256, digest, sig, k):
			return true
	return false


## Parsed manifest if it's well formed, else {}.
static func parse_manifest(bytes: PackedByteArray) -> Dictionary:
	var d: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not (d is Dictionary):
		return {}
	var m: Dictionary = d
	for key: String in ["version", "sha256", "size", "engine"]:
		if not m.has(key):
			return {}
	if parse_version(String(m["version"])).is_empty():
		return {}
	return m


static func file_sha256(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		h.update(f.get_buffer(65536))
	return h.finish().hex_encode()


## "v0.2.24" -> [0, 2, 24]; [] if it isn't a version.
static func parse_version(v: String) -> Array[int]:
	var s: String = v.strip_edges().trim_prefix("v")
	var parts: PackedStringArray = s.split(".")
	var out: Array[int] = []
	if parts.size() != 3:
		return out
	for p: String in parts:
		if not p.is_valid_int():
			return [] as Array[int]
		out.append(p.to_int())
	return out


## > 0 if a is newer than b.
static func compare(a: String, b: String) -> int:
	var x: Array[int] = parse_version(a)
	var y: Array[int] = parse_version(b)
	if x.is_empty() or y.is_empty():
		return 0
	for i: int in 3:
		if x[i] != y[i]:
			return 1 if x[i] > y[i] else -1
	return 0


static func load_state() -> Dictionary:
	var st: Dictionary = {"good": "", "trying": "", "pending": "", "bad": []}
	if FileAccess.file_exists(STATE_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
		if d is Dictionary:
			for k: String in st.keys():
				if (d as Dictionary).has(k):
					st[k] = d[k]
	return st


## Written to a temp file and renamed, so a crash mid-write never leaves a broken state file.
static func save_state(st: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var tmp: String = STATE_PATH + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(st))
	f.close()
	DirAccess.rename_absolute(tmp, STATE_PATH)


static func version_dir(v: String) -> String:
	return DIR + "/" + v


## Does user://updates/<v> hold a sealed, intact pack? Returns its pack path or "".
static func verified_pack(v: String, key: CryptoKey = null) -> String:
	var d: String = version_dir(v)
	var mpath: String = d + "/latest.json"
	var spath: String = d + "/latest.sig"
	var ppath: String = d + "/game.pck"
	if not (FileAccess.file_exists(mpath) and FileAccess.file_exists(spath) and FileAccess.file_exists(ppath)):
		return ""
	var mb: PackedByteArray = FileAccess.get_file_as_bytes(mpath)
	if not seal_ok(mb, FileAccess.get_file_as_string(spath), key):
		return ""
	var m: Dictionary = parse_manifest(mb)
	if m.is_empty() or String(m["version"]) != v or String(m["engine"]) != engine_version():
		return ""
	if file_sha256(ppath) != String(m["sha256"]).to_lower():
		return ""
	return ppath


static func engine_version() -> String:
	var e: Dictionary = Engine.get_version_info()
	return "%d.%d" % [int(e["major"]), int(e["minor"])]
