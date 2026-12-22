extends RefCounted
## Version of this build and the public half of the update seal. The one place the version
## number lives (DebugArena.GAME_VERSION reads it). PUBLIC_KEY is written by tools/make_keys.gd;
## empty = this build never accepts updates. EXTRA_PUBLIC_KEYS: other people allowed to release (added
## with `make_keys.gd -- extra`). To take someone's access away, delete their key and release that.
const VERSION: String = "v0.2.37"
const PUBLIC_KEY: String = """-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAt4tTB1udXr/a5Qhda6Tw
Y2nOhRJmCF5GIjPc4Tdpw5qlJD5owEFuR+Al60bdfDbZQwkHJqMUMJ2+3Cvf9DZF
e8xBPajQ8OaiCtuW80q+eSA//EhExrSaMAzUubBlFZsQpYn6XXKOQNBGe+RNnCoh
iRN9xdB8CCDcSM8kfFn1AHYY/JWc5J+EYH4sECTAwSDpwoJhNiRPM83LQJniVUOS
+jVN0262Curqguer8NBvLtWYIZSF/NeNuBr1EfOjKv/aYCcwfToSZV4KwNwUpDUN
6j6uagl5hDc11Ay7SUACXPQyKZ7o4z3QohBvTgBWsWZAkacyl5gy/AKTbPBil4QM
1wIDAQAB
-----END PUBLIC KEY-----"""
const EXTRA_PUBLIC_KEYS: Array[String] = [
"""-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqa7foMULWAjs7vEHoMcg
3lANnZxCjH7stc94jB+nPrM+5LpE/j5ZoAco7GIOYJgKBQv7F79r5hQpor/5TVx4
fCcJKgPbgqxBVn71yIlJvhCpeKP7RnP9uLd64kp+qotxAa7Jtb7PCVuZM5ajLQir
lBpwNTBeX0EygFeSS0ewh8WY7RlyucZIT20GNzyUg/l3OnJ2NgculaaoclgAXDaI
yGXiNwt5Q3CMTJsj0ixkcibG9Qa+edMJegMzw6xYiD7qNCzqM4PF08PvE2QwnmkI
Xyd1EqKAlRUa2ezZiHgjebW7YoR3zKjIRas43jIujoNa4GMqGkT9TieziOTWi00t
8QIDAQAB
-----END PUBLIC KEY-----""",
]
