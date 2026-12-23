class_name LanAddress
extends RefCounted
## This device's local network address, and the last address the player joined.

# Adapters that exist on development PCs but that another headset cannot reach.
const VIRTUAL_ADAPTERS := ["vethernet", "virtualbox", "vmware", "hyper-v", "wsl", "docker", "tailscale", "zerotier", "loopback"]

## Private IPv4 addresses, most likely home network first.
## Virtual adapters are listed only when there is nothing else.
static func local_addresses() -> PackedStringArray:
	var ranked: Array[Dictionary] = []
	for iface in IP.get_local_interfaces():
		var label := (str(iface.get("friendly", "")) + " " + str(iface.get("name", ""))).to_lower()
		var penalty := 0
		for v: String in VIRTUAL_ADAPTERS:
			if label.contains(v):
				penalty = 10
		for address: String in iface.get("addresses", []):
			var rank := _rank(address)
			if rank >= 0:
				ranked.append({"address": address, "rank": rank + penalty})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["rank"] < b["rank"])
	var out := PackedStringArray()
	for r in ranked:
		if r["rank"] >= 10 and not out.is_empty():
			break
		if not out.has(r["address"]):
			out.append(r["address"])
	return out

static func _rank(address: String) -> int:
	if address.begins_with("192.168."):
		return 0
	if address.begins_with("10."):
		return 1
	var parts := address.split(".")
	if parts.size() == 4 and parts[0] == "172" and parts[1].to_int() >= 16 and parts[1].to_int() <= 31:
		return 2
	return -1   # IPv6, loopback, link-local or public

## The address friends should use, or "" without a network.
static func mine() -> String:
	var all := local_addresses()
	return "" if all.is_empty() else all[0]

## What the player typed (a code or a full address) as an address, or "" if it is neither.
static func resolve(typed: String) -> String:
	return typed if is_valid(typed) else LanCode.decode(typed, mine())

## Code of the last game joined, or "" if it was on another network.
static func last_code() -> String:
	var last := str(PlayerPrefs.read("last_address", ""))
	var code := LanCode.encode(last)
	return code if code != "" and LanCode.decode(code, mine()) == last else ""

static func remember(address: String) -> void:
	PlayerPrefs.write("last_address", address)

static func is_valid(address: String) -> bool:
	var parts := address.split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if not p.is_valid_int() or p.to_int() < 0 or p.to_int() > 255:
			return false
	return true
