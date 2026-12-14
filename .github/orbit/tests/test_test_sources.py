import importlib.util
from pathlib import Path
import unittest

HERE = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("check_test_sources", HERE / "check_test_sources.py")
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)

PACKAGE = '''let logic = [
    "Shared",
    "Orbit/AI",
    "Orbit/Design/AppPins.swift",
]
let sources = logic + ["OrbitTests"]
'''

PROJECT = '''targets:
  Orbit:
    sources:
      - Orbit
  OrbitTests:
    type: bundle.unit-test
    sources:
      - OrbitTests/HealthKitTests.swift
      - Shared
      - Orbit/Design/AppPins.swift
    info:
      path: OrbitTests/Info.plist
  OrbitWidgets:
    sources:
      - Orbit/AI
'''


class TestSourcesTests(unittest.TestCase):
    def test_the_repo_is_in_sync(self):
        self.assertEqual(checker.main(), 0)

    def test_reads_both_lists(self):
        self.assertEqual(checker.logic_paths(PACKAGE), ["Shared", "Orbit/AI", "Orbit/Design/AppPins.swift"])
        self.assertEqual(checker.test_target_sources(PROJECT),
                         ["OrbitTests/HealthKitTests.swift", "Shared", "Orbit/Design/AppPins.swift"])

    def test_a_logic_folder_missing_from_the_test_target_is_reported(self):
        gaps = checker.missing(checker.logic_paths(PACKAGE), checker.test_target_sources(PROJECT))
        self.assertEqual(gaps, ["Orbit/AI"])

    def test_a_parent_folder_covers_a_file(self):
        self.assertEqual(checker.missing(["Orbit/SystemData/DataPermissions.swift"], ["Orbit/SystemData"]), [])
        self.assertEqual(checker.missing(["Orbit/SystemDataX.swift"], ["Orbit/SystemData"]), ["Orbit/SystemDataX.swift"])


if __name__ == "__main__":
    unittest.main()
