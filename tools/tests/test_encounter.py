import json
import unittest
from pathlib import Path
from tools.check_draft_data import check_encounter


class TestEncounter(unittest.TestCase):
    def test_schema(self):
        rows = json.loads((Path(__file__).resolve().parents[2] / "draft-data/creatures.json").read_text("utf8"))["entries"]
        for row in rows[-4:]:
            self.assertFalse(check_encounter(row))
            for key in row["encounter"]:
                self.assertTrue(check_encounter(dict(row, encounter={**row["encounter"], key: -10001})))
