class_name ValueNoise
extends RefCounted
## Простой детерминированный value-noise (без глобальных rand*).
## Используется генератором планеты для рельефа и лесов.

var seed_value: int = 0
var perm: PackedInt32Array = PackedInt32Array()


func _init(p_seed: int = 1) -> void:
	seed_value = p_seed
	perm.resize(512)
	var rng: DetRng = DetRng.new(p_seed)
	var base: Array[int] = []
	base.resize(256)
	for i: int in range(256):
		base[i] = i
	# Перемешивание Фишера — Йетса.
	for i: int in range(255, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = base[i]
		base[i] = base[j]
		base[j] = tmp
	for i: int in range(512):
		perm[i] = base[i & 255]


func _hash(ix: int, iy: int) -> float:
	var h: int = perm[ix & 255] + perm[iy & 255]
	h = perm[h & 255]
	return float(h) / 255.0


## Значение шума в [0, 1] для точки (x, y).
func sample(x: float, y: float) -> float:
	var x0: int = int(floor(x))
	var y0: int = int(floor(y))
	var fx: float = x - float(x0)
	var fy: float = y - float(y0)
	# Сглаживание (smoothstep).
	var sx: float = fx * fx * (3.0 - 2.0 * fx)
	var sy: float = fy * fy * (3.0 - 2.0 * fy)
	var v00: float = _hash(x0, y0)
	var v10: float = _hash(x0 + 1, y0)
	var v01: float = _hash(x0, y0 + 1)
	var v11: float = _hash(x0 + 1, y0 + 1)
	var a: float = lerpf(v00, v10, sx)
	var b: float = lerpf(v01, v11, sx)
	return lerpf(a, b, sy)


## Фрактальный шум (сумма октав) в [0, 1].
func fbm(x: float, y: float, octaves: int = 3) -> float:
	var total: float = 0.0
	var amp: float = 1.0
	var norm: float = 0.0
	var freq: float = 1.0
	for i: int in range(octaves):
		total += sample(x * freq, y * freq) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.0
	return total / norm if norm > 0.0 else 0.0
