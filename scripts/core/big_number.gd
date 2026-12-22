class_name BigNumber
extends RefCounted

## Maneja los numeros grandes
# Esto lo robe en un simil cooke clicker
# Hay que mejorarlo y ponerle no los suffixes
var mantissa: float = 0.0
var exponent: int = 0

const SUFFIXES: Array[String] = [
	"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc"
]


func _init(m: float = 0.0, e: int = 0) -> void:
	mantissa = m
	exponent = e
	_normalize()


static func zero() -> BigNumber:
	return BigNumber.new(0.0, 0)


static func from_float(val: float) -> BigNumber:
	return BigNumber.new(val, 0)


static func from_parts(m: float, e: int) -> BigNumber:
	return BigNumber.new(m, e)


func duplicate_bn() -> BigNumber:
	return BigNumber.new(mantissa, exponent)


func _normalize() -> void:
	if is_nan(mantissa) or is_inf(mantissa) or absf(mantissa) < 1e-12:
		mantissa = 0.0
		exponent = 0
		return

	var sign_val: float = -1.0 if mantissa < 0.0 else 1.0
	var abs_m: float = absf(mantissa)
	var shift: int = int(floor(log(abs_m) / log(10.0)))
	if shift != 0:
		abs_m /= pow(10.0, float(shift))
		exponent += shift

	# Guard floating-point rounding near boundaries
	while abs_m >= 10.0:
		abs_m /= 10.0
		exponent += 1
	while abs_m < 1.0 and abs_m > 0.0:
		abs_m *= 10.0
		exponent -= 1

	mantissa = sign_val * abs_m


func is_zero() -> bool:
	return mantissa == 0.0


func add(other: BigNumber) -> BigNumber:
	if is_zero():
		return other.duplicate_bn()
	if other.is_zero():
		return duplicate_bn()

	var diff: int = exponent - other.exponent
	if diff > 15:
		return duplicate_bn()
	if diff < -15:
		return other.duplicate_bn()

	if diff >= 0:
		return BigNumber.new(mantissa + other.mantissa / pow(10.0, float(diff)), exponent)
	else:
		return BigNumber.new(other.mantissa + mantissa / pow(10.0, float(-diff)), other.exponent)


func sub(other: BigNumber) -> BigNumber:
	return add(BigNumber.new(-other.mantissa, other.exponent))


func mul(other: BigNumber) -> BigNumber:
	if is_zero() or other.is_zero():
		return BigNumber.zero()
	return BigNumber.new(mantissa * other.mantissa, exponent + other.exponent)


func mul_float(factor: float) -> BigNumber:
	if is_zero() or absf(factor) < 1e-12:
		return BigNumber.zero()
	return BigNumber.new(mantissa * factor, exponent)


func div(other: BigNumber) -> BigNumber:
	if is_zero() or other.is_zero():
		return BigNumber.zero()
	return BigNumber.new(mantissa / other.mantissa, exponent - other.exponent)


func div_float(divisor: float) -> BigNumber:
	if is_zero() or absf(divisor) < 1e-12:
		return BigNumber.zero()
	return BigNumber.new(mantissa / divisor, exponent)


func pow_int(n: int) -> BigNumber:
	if n == 0:
		return BigNumber.from_float(1.0)
	if is_zero():
		return BigNumber.zero()
	var abs_m: float = absf(mantissa)
	var total_log10: float = (log(abs_m) / log(10.0) + float(exponent)) * float(n)
	var new_exp: int = int(floor(total_log10))
	var frac: float = total_log10 - float(new_exp)
	var new_m: float = pow(10.0, frac)
	if mantissa < 0.0 and (n % 2 != 0):
		new_m = -new_m
	return BigNumber.new(new_m, new_exp)


func floor_bn() -> BigNumber:
	if exponent < 0:
		return BigNumber.zero()
	if exponent < 12:
		return BigNumber.from_float(floor(to_float()))
	return duplicate_bn()


func compare(other: BigNumber) -> int:
	var s1: int = 0 if is_zero() else (1 if mantissa > 0.0 else -1)
	var s2: int = 0 if other.is_zero() else (1 if other.mantissa > 0.0 else -1)
	if s1 != s2:
		return 1 if s1 > s2 else -1
	if s1 == 0:
		return 0
	if exponent != other.exponent:
		var exp_cmp: int = 1 if exponent > other.exponent else -1
		return exp_cmp * s1
	if absf(mantissa - other.mantissa) < 1e-9:
		return 0
	return 1 if mantissa > other.mantissa else -1


func gte(other: BigNumber) -> bool:
	return compare(other) >= 0


func lt(other: BigNumber) -> bool:
	return compare(other) < 0


func to_float() -> float:
	if is_zero():
		return 0.0
	if exponent > 300:
		return INF if mantissa > 0.0 else -INF
	if exponent < -300:
		return 0.0
	return mantissa * pow(10.0, float(exponent))


func format(decimals: int = 2) -> String:
	if is_zero():
		return "0"
	if exponent < 3 and exponent >= 0:
		var val: float = to_float()
		if absf(val - round(val)) < 0.05:
			return str(int(round(val)))
		return ("%." + str(min(decimals, 1)) + "f") % val
	if exponent < 0:
		return ("%.2f") % to_float()

	var tier: int = int(floor(float(exponent) / 3.0))
	if tier < SUFFIXES.size() and exponent < 18:
		var scaled: float = mantissa * pow(10.0, float(exponent - tier * 3))
		var fmt: String = "%." + str(decimals) + "f%s"
		return fmt % [scaled, SUFFIXES[tier]]

	return ("%." + str(decimals) + "fe%d") % [mantissa, exponent]
