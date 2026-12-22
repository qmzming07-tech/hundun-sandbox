extends TestCase


func test_golden_signals() -> void:
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/core/golden/encounter.json"))
	for row: Dictionary in cases:
		assert_eq(EncounterRule.resolve_dict(row.input), row.expected)
