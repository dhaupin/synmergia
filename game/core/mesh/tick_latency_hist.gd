## Fixed-memory microsecond histogram for mesh harness tick latency.
## T157-SYN-ZPJ83: the 30-minute soak collects hundreds of thousands of
## ticks. Storing every sample in an Array grew RSS linearly with run time
## (~460 KB/min for 16 packed shards), so latency distributions are kept in
## fixed-size 100 us bins (0..1 s) with the exact max tracked separately.
extends RefCounted

const BIN_US: int = 100
const MAX_US: int = 1000000
const BIN_COUNT: int = MAX_US / BIN_US + 1

var bins: PackedInt32Array = PackedInt32Array()
var count: int = 0
var max_us: int = 0


func _init() -> void:
	bins.resize(BIN_COUNT)
	bins.fill(0)


func add(us: int) -> void:
	var v: int = max(0, us)
	count += 1
	if v > max_us:
		max_us = v
	var idx: int = mini(v / BIN_US, BIN_COUNT - 1)
	bins[idx] = bins[idx] + 1


## Same nearest-rank quantile index the sorted-array helper used. Returns the
## conservative upper bucket edge, clipped to the exact max in the last bucket.
func percentile(fraction: float) -> int:
	if count <= 0:
		return -1
	var rank: int = int(round(float(count - 1) * fraction))
	rank = clampi(rank, 0, count - 1)
	var acc: int = 0
	for i in range(BIN_COUNT):
		acc += bins[i]
		if acc > rank:
			var upper: int = (i + 1) * BIN_US
			if i == BIN_COUNT - 1:
				return max_us
			return mini(upper, max_us)
	return max_us
