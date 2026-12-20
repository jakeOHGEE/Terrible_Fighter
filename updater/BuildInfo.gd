extends RefCounted
## Version of this build and the public half of the update seal. The one place the version
## number lives (DebugArena.GAME_VERSION reads it). PUBLIC_KEY is written by tools/make_keys.gd;
## empty = this build never accepts updates.
const VERSION: String = "v0.2.29"
const PUBLIC_KEY: String = """-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAt4tTB1udXr/a5Qhda6Tw
Y2nOhRJmCF5GIjPc4Tdpw5qlJD5owEFuR+Al60bdfDbZQwkHJqMUMJ2+3Cvf9DZF
e8xBPajQ8OaiCtuW80q+eSA//EhExrSaMAzUubBlFZsQpYn6XXKOQNBGe+RNnCoh
iRN9xdB8CCDcSM8kfFn1AHYY/JWc5J+EYH4sECTAwSDpwoJhNiRPM83LQJniVUOS
+jVN0262Curqguer8NBvLtWYIZSF/NeNuBr1EfOjKv/aYCcwfToSZV4KwNwUpDUN
6j6uagl5hDc11Ay7SUACXPQyKZ7o4z3QohBvTgBWsWZAkacyl5gy/AKTbPBil4QM
1wIDAQAB
-----END PUBLIC KEY-----"""
