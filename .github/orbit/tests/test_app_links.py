import copy
import importlib.util
import json
from pathlib import Path
import unittest

HERE = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("check_app_links", HERE / "check_app_links.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


class AppLinksTests(unittest.TestCase):
    def setUp(self):
        self.data, self.errors = checker.check()
        self.schema = json.loads((checker.REPO / "docs/app-links.schema.json").read_text())

    def problems(self, data):
        errors = []
        checker.validate(data, self.schema, self.schema, "$", errors)
        if not errors:
            checker.semantic(data, errors)
        return errors

    def test_shipped_list_is_valid(self):
        self.assertEqual(self.errors, [])

    def test_required_apps_are_present(self):
        ids = {app["id"] for app in self.data["apps"]}
        for needed in ("chatgpt", "claude", "t3-code", "opencode", "shortcuts", "settings"):
            self.assertIn(needed, ids)

    def test_rejects_unknown_key_and_bad_confidence(self):
        bad = copy.deepcopy(self.data)
        bad["apps"][0]["extra"] = 1
        bad["apps"][0]["confidence"] = "certain"
        self.assertEqual(len(self.problems(bad)), 2)

    def test_rejects_undeclared_scheme_in_deep_link(self):
        bad = copy.deepcopy(self.data)
        bad["apps"][0]["deepLinks"].append({"purpose": "x", "url": "madeupscheme://open"})
        self.assertTrue(any("madeupscheme" in e for e in self.problems(bad)))

    def test_rejects_duplicate_id(self):
        bad = copy.deepcopy(self.data)
        bad["apps"].append(copy.deepcopy(bad["apps"][0]))
        self.assertTrue(any("duplicate id" in e for e in self.problems(bad)))


if __name__ == "__main__":
    unittest.main()
