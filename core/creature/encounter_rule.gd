class_name EncounterRule
extends RefCounted


static func resolve_dict(s: Dictionary) -> Dictionary:
	var sensed := false
	match s.habitat:
		"nest": sensed = true
		"air": sensed = not s.get("hidden", false)
		"pool": sensed = s.get("ripple", false)
		"wall": sensed = s.get("tremor", false)
	return {"warn": sensed and s.clear and s.in_range and s.available}
