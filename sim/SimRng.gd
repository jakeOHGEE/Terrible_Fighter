## Tiny deterministic RNG (xorshift32). The state is a plain int stored in FightState,
## so saving/restoring the fight state also saves/restores the random sequence.
extends RefCounted

const MASK32: int = 0xFFFFFFFF


static func next(state: int) -> int:
	var x: int = state & MASK32
	if x == 0:
		x = 0x6D2B79F5
	x ^= (x << 13) & MASK32
	x ^= x >> 17
	x ^= (x << 5) & MASK32
	return x & MASK32


## FNV-1a style mix of one integer into a running 32-bit hash. Used for per-frame checksums.
static func hash_int(h: int, value: int) -> int:
	var v: int = value & MASK32
	for i: int in 4:
		h = ((h ^ ((v >> (i * 8)) & 0xFF)) * 16777619) & MASK32
	var hi: int = (value >> 32) & MASK32
	for i: int in 4:
		h = ((h ^ ((hi >> (i * 8)) & 0xFF)) * 16777619) & MASK32
	return h
