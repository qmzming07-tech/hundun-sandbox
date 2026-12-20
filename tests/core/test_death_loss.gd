extends TestCase


func test_death_loss_golden() -> void:
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/core/golden/death_loss.json"))
	assert_eq(cases.size(), 4)
	for row: Dictionary in cases:
		var snapshot: Dictionary = row.input.duplicate(true)
		var result := DeathLoss.resolve_dict(snapshot)
		assert_eq(JSON.parse_string(JSON.stringify(result)), row.expected, row.name)
		assert_eq(snapshot, row.input)
