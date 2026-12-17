extends Node
## 主场景占位。阶段 1 起在这里接入世界渲染。表现层只读规则层的结果。

@onready var _label: Label = $Label


func _ready() -> void:
	var data := WorldData.new()
	if not data.load_from():
		_label.text = "world-data 加载失败：\n" + "\n".join(data.errors)
		return
	var lines: PackedStringArray = ["混沌七天：荒星（灰盒）", "world-data v%s" % data.data_version, ""]
	for t: Dictionary in data.table("tiles"):
		var r := data.rank_of(t["id"])
		lines.append("%s  位格 %d.%d" % [data.text(t["name_key"]), r.rank, r.sub_rank])
	_label.text = "\n".join(lines)
