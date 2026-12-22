extends Node
## In-game update check (runs on every launch, in the background; the game never waits on it).
##
##   check():    asks GitHub for the latest release of the game's public repo. Downloads only
##               its small sealed manifest (latest.json + latest.sig) and checks the seal.
##               A genuine, newer manifest for this engine -> signal update_available.
##   download(): only when the player chooses it. Downloads game.pck as game.pck.part, checks
##               size and SHA-256 against the sealed manifest, then renames it into place and
##               marks it "pending". It's used on the next launch (Boot.gd), and if that launch
##               doesn't reach the arena, Boot rolls back to the previous version.
##
## Never downloads from anywhere but this repo's GitHub releases, never runs anything it
## downloads except a sealed game pack, and never touches the exe or the version in use.
const UpdateStore := preload("res://updater/UpdateStore.gd")

const RELEASES_API: String = "https://api.github.com/repos/jakeOHGEE/Terrible_Fighter/releases/latest"
const ASSET_PREFIX: String = "https://github.com/jakeOHGEE/Terrible_Fighter/releases/download/"
const MAX_MANIFEST_BYTES: int = 16384
const MAX_PACK_BYTES: int = 64 * 1024 * 1024

signal status_changed(text: String)
signal update_available(version: String)
signal update_ready(version: String)

## For tests only: point at a local server (then http and that prefix are allowed).
var api_url: String = RELEASES_API
var asset_prefix: String = ASSET_PREFIX
var current_version: String = ""
var key: CryptoKey = null # null = any key this exe trusts (its own UpdateStore decides, as Boot will)

var state: String = "idle"          # idle, checking, available, downloading, ready, none, failed
var latest: Dictionary = {}          # the sealed manifest of the newer version
var _manifest_bytes: PackedByteArray = PackedByteArray()
var _sig: String = ""
var _pack_url: String = ""
var _http: HTTPRequest
var last_error: String = ""        # why the last check / download stopped (shown on screen, logged)


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	_http.use_threads = true
	add_child(_http)
	if current_version == "":
		current_version = UpdateStore.build_version()


## The arena is up: this version works, keep it (clears Boot's "trying" flag).
static func mark_running() -> void:
	var st: Dictionary = UpdateStore.load_state()
	if String(st["trying"]) != "":
		st["good"] = st["trying"]
		if String(st["pending"]) == String(st["trying"]):
			st["pending"] = ""
		st["trying"] = ""
		UpdateStore.save_state(st)


func check() -> void:
	if key == null and UpdateStore.public_key() == null:
		_none("this build has no update seal") # never accept updates
		return
	if state == "checking" or state == "downloading":
		return
	_set_state("checking", "")
	print("[updater] running ", current_version, ", asking ", api_url)
	var rel: Dictionary = await _get_json(api_url, ["Accept: application/vnd.github+json"])
	if rel.is_empty():
		_fail("couldn't reach GitHub (" + last_error + ")")
		return
	var urls: Dictionary = {}
	for a: Variant in rel.get("assets", []):
		if a is Dictionary:
			urls[String(a.get("name", ""))] = String(a.get("browser_download_url", ""))
	for need: String in ["latest.json", "latest.sig", "game.pck"]:
		if not urls.has(need):
			_none("latest release has no " + need)
			return
		if not String(urls[need]).begins_with(asset_prefix):
			_none(need + " isn't on this repo's releases")
			return
	var mb: PackedByteArray = await _get_bytes(urls["latest.json"], MAX_MANIFEST_BYTES)
	var sb: PackedByteArray = await _get_bytes(urls["latest.sig"], MAX_MANIFEST_BYTES)
	if mb.is_empty() or sb.is_empty():
		_fail("couldn't download the release notes (" + last_error + ")")
		return
	if not UpdateStore.seal_ok(mb, sb.get_string_from_utf8(), key):
		_fail("this game can't use that update - download the new full game from GitHub")
		return
	var m: Dictionary = UpdateStore.parse_manifest(mb)
	if m.is_empty():
		_fail("the release notes are unreadable")
		return
	if UpdateStore.compare(String(m["version"]), current_version) <= 0:
		_none("latest is %s, already up to date" % m["version"])
		return
	var st: Dictionary = UpdateStore.load_state()
	if (st["bad"] as Array).has(String(m["version"])):
		_none(String(m["version"]) + " crashed before, skipped")
		return
	if String(m["engine"]) != UpdateStore.engine_version():
		latest = m
		_set_state("needs_exe", "Terrible Fighter %s is out - download the new game from GitHub" % m["version"])
		return
	latest = m
	_manifest_bytes = mb
	_sig = sb.get_string_from_utf8()
	_pack_url = urls["game.pck"]
	if UpdateStore.verified_pack(String(m["version"]), key) != "":
		_mark_pending(String(m["version"])) # already downloaded earlier
		return
	_set_state("available", "Update %s available" % m["version"])
	update_available.emit(String(m["version"]))


func download() -> void:
	if state != "available":
		return
	var v: String = latest["version"]
	var d: String = UpdateStore.version_dir(v)
	DirAccess.make_dir_recursive_absolute(d)
	var part: String = d + "/game.pck.part"
	_set_state("downloading", "Downloading %s..." % v)
	_http.download_file = part
	_http.body_size_limit = MAX_PACK_BYTES
	var err: int = _http.request(_pack_url)
	if err != OK:
		_fail_download(part)
		return
	var res: Array = await _http.request_completed
	_http.download_file = ""
	_http.body_size_limit = -1
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		last_error = "network result %d, HTTP %d" % [int(res[0]), int(res[1])]
		_fail_download(part)
		return
	# The pack must be exactly what the sealed manifest says.
	var f: FileAccess = FileAccess.open(part, FileAccess.READ)
	var size: int = f.get_length() if f != null else -1
	if f != null:
		f.close()
	if size != int(latest["size"]) or UpdateStore.file_sha256(part) != String(latest["sha256"]).to_lower():
		last_error = "downloaded file doesn't match its seal"
		_fail_download(part)
		return
	# Manifest and seal next to it (Boot checks them again every launch), then the pack.
	_write(d + "/latest.json", _manifest_bytes)
	_write(d + "/latest.sig", _sig.to_utf8_buffer())
	DirAccess.remove_absolute(d + "/game.pck")
	if DirAccess.rename_absolute(part, d + "/game.pck") != OK or UpdateStore.verified_pack(v, key) == "":
		_fail_download(part)
		return
	_mark_pending(v)


func _mark_pending(v: String) -> void:
	var st: Dictionary = UpdateStore.load_state()
	st["pending"] = v
	UpdateStore.save_state(st)
	_set_state("ready", "Update %s ready - restart the game to use it" % v)
	update_ready.emit(v)


func _fail_download(part: String) -> void:
	DirAccess.remove_absolute(part)
	print("[updater] download failed: ", last_error)
	_set_state("failed", "Update download failed (%s) - your game is unchanged" % last_error)


func _set_state(s: String, text: String) -> void:
	state = s
	print("[updater] ", s, ("  " + text) if text != "" else "", ("  (" + last_error + ")") if last_error != "" and s in ["failed", "none"] else "")
	status_changed.emit(text)


func _fail(why: String) -> void:
	last_error = why
	_set_state("failed", "Update check failed: " + why)


func _none(why: String) -> void:
	last_error = why
	_set_state("none", "")


func _write(path: String, bytes: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()


func _get_bytes(url: String, limit: int) -> PackedByteArray:
	_http.body_size_limit = limit
	var err: int = _http.request(url, ["User-Agent: TerribleFighter"])
	if err != OK:
		_http.body_size_limit = -1
		last_error = "request error %d" % err
		return PackedByteArray()
	var res: Array = await _http.request_completed
	_http.body_size_limit = -1
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		last_error = "network result %d, HTTP %d" % [int(res[0]), int(res[1])]
		return PackedByteArray()
	return res[3]


func _get_json(url: String, headers: Array) -> Dictionary:
	_http.body_size_limit = 1024 * 1024
	var h: PackedStringArray = PackedStringArray(headers)
	h.append("User-Agent: TerribleFighter")
	var err: int = _http.request(url, h)
	if err != OK:
		_http.body_size_limit = -1
		last_error = "request error %d" % err
		return {}
	var res: Array = await _http.request_completed
	_http.body_size_limit = -1
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		last_error = "network result %d, HTTP %d" % [int(res[0]), int(res[1])]
		return {}
	var d: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return d if d is Dictionary else {}
