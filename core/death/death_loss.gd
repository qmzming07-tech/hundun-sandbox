class_name DeathLoss
extends RefCounted
## 输入只读。袋内数量 bags 不计入随身，调用方可省略受保护库存。


static func resolve_dict(snapshot: Dictionary) -> Dictionary:
	var drops := {}
	var carry: Dictionary = snapshot.get("carry", {})
	for item: String in carry:
		var count := int(carry[item]) >> 1
		if count > 0:
			drops[item] = count
	var lost := floorf(float(snapshot.get("lingji", 0)) * float(snapshot.get("loss_ratio", 0)))
	return {"lost": lost, "drops": drops}
