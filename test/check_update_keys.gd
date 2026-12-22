## Who can seal an update: the main key still works (checked with the real 0.0.9 release), a stranger's
## key and a changed manifest don't, every key in BuildInfo loads, and the game starts at the boot step.
## Run: godot --headless --path . -s res://test/check_update_keys.gd
extends SceneTree

const UpdateStore := preload("res://updater/UpdateStore.gd")
const BuildInfo := preload("res://updater/BuildInfo.gd")
# latest.json and latest.sig of release 0.0.9, sealed by the owner.
const REAL_MANIFEST: String = '{"engine":"4.8","sha256":"29a7968fdc487dbdbc5d4d6ba54c3f11a37dc6e5c42abe72a7d548e034046074","size":346716,"version":"v0.2.36"}'
const REAL_SEAL: String = "XWkgW3g5ykOV75YgKkNz4FLTMKydetPGD6saUoJQ3pv/u3k/xT3nus8502Q2rk6Y6vs4ZqFJPdxSqcEV+UtZIEXAz9u3J4KfL/5ST9/7LRoTzdylYuilSvuuZbGZdYRX4zysJCPlRcKT+jT0vXk0CMFzagQMbsnBQSy/kEtVQRACnn92PAfwwFwwiPWw8LfTc6E+oyrIAtE7+8H4eWKVKVAd//+ac1ByE+UnkLe1DM5WZ4ah69/BTWA4zf4cRAdHrANvT6aMVviVODAgDUf9zVtwgApvXelFWv9fpImpnclB2NdFrCpnTF8Tx8XrWOpZJK3tm0ZnkZwwSkIhdM1XdA=="

var fails: int = 0
var checks: int = 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])


func _init() -> void:
	var real: PackedByteArray = REAL_MANIFEST.to_utf8_buffer()
	_check(UpdateStore.seal_ok(real, REAL_SEAL), "the owner's real release is accepted")
	_check(not UpdateStore.seal_ok(REAL_MANIFEST.replace("v0.2.36", "v9.9.9").to_utf8_buffer(), REAL_SEAL), "a changed manifest is refused")
	_check(not UpdateStore.seal_ok(real, ""), "no seal is refused")
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(real)
	var stranger: CryptoKey = Crypto.new().generate_rsa(2048)
	var sig: String = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, h.finish(), stranger))
	_check(UpdateStore.seal_ok(real, sig, stranger), "test: the stranger's seal is well made")
	_check(not UpdateStore.seal_ok(real, sig), "a stranger's key is refused")
	_check(UpdateStore.trusted_keys().size() == 1 + BuildInfo.EXTRA_PUBLIC_KEYS.size(), "every key in BuildInfo loads (%d)" % UpdateStore.trusted_keys().size())
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://updater/Boot.tscn",
		"the game starts at updater/Boot.tscn (otherwise updates download but are never used)")
	print("%d / %d update key checks passed" % [checks - fails, checks])
	quit(1 if fails > 0 else 0)
