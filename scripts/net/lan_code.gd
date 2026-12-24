class_name LanCode
extends RefCounted
## Turns a local address into a 4-letter code and back. No server involved.
## The code holds the last two numbers of the address. The joiner supplies the first two from
## their own address, so both must be on the same network. Many typos are rejected.

const LETTERS := "BCDFGHJKLMNPQRSTVWXZ"   # no vowels: no accidental words, and no 0/O or 1/I mix-ups
const LENGTH := 4
const SPACE := 131072                      # 2^17: 16 address bits and 1 check bit
const SCRAMBLE := 74565                    # odd, so it can be undone. Makes neighbours look different
const UNSCRAMBLE := 63373                 # SCRAMBLE * UNSCRAMBLE = 1 (mod SPACE)

static func encode(address: String) -> String:
	if not LanAddress.is_valid(address):
		return ""
	var parts := address.split(".")
	var host := parts[2].to_int() * 256 + parts[3].to_int()
	var value := ((host * 2 + _check_bit(host)) * SCRAMBLE) % SPACE
	var code := ""
	for i in LENGTH:
		code = LETTERS[value % LETTERS.length()] + code
		value /= LETTERS.length()
	return code

## Returns the full address, or "" if this can't be a real code.
static func decode(code: String, my_address: String) -> String:
	if code.length() != LENGTH or not LanAddress.is_valid(my_address):
		return ""
	var value := 0
	for c in code.to_upper():
		var digit := LETTERS.find(c)
		if digit < 0:
			return ""
		value = value * LETTERS.length() + digit
	if value >= SPACE:
		return ""
	value = (value * UNSCRAMBLE) % SPACE
	var host := value >> 1
	if (value & 1) != _check_bit(host):
		return ""
	var mine := my_address.split(".")
	return "%s.%s.%d.%d" % [mine[0], mine[1], host >> 8, host & 255]

static func uses_code_letters(typed: String) -> bool:
	for c in typed.to_upper():
		if not LETTERS.contains(c):
			return false
	return typed != ""

static func _check_bit(value: int) -> int:
	var bit := 0
	while value > 0:
		bit ^= value & 1
		value >>= 1
	return bit
