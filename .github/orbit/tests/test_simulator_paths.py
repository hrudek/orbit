from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_orbit import module

paths = module('orbit_simulator_paths', 'simulator-paths.py')


class SimulatorPathTests(unittest.TestCase):
    def test_app_targets_project_and_simulator_job_need_the_simulator(self):
        for path in (
            'Orbit/AI/AIProvider.swift', 'OrbitTests/StoreTests.swift', 'OrbitWatch/StepReader.swift',
            'OrbitWidgets/Widgets.swift', 'Shared/MiniApp/MiniAppManifest.swift', 'project.yml',
            'Orbit/MiniApps/steps.miniapp.json', 'Orbit/Assets.xcassets/Contents.json',
            'Orbit/Orbit.entitlements', 'OrbitKeyboard/Info.plist', 'config/Info.plist',
            '.github/workflows/orbit-simulator.yml', '.github/orbit/simulator.sh',
            '.github/orbit/simulator-paths.py',
        ):
            with self.subTest(path=path):
                self.assertTrue(paths.needs_simulator(path))

    def test_docs_integrations_and_linux_only_changes_skip_it(self):
        for path in (
            'README.md', 'Orbit/NOTES.md', 'docs/miniapp.schema.json', 'docs/design/home.png',
            'integrations/executor-orbit/src/index.ts', 'Package.swift', '.github/orbit/linux-test.sh',
            '.github/workflows/orbit-checks.yml', '.github/orbit/checks.sh', '.gitignore', 'Orbit.xcodeproj',
        ):
            with self.subTest(path=path):
                self.assertFalse(paths.needs_simulator(path))


if __name__ == '__main__':
    unittest.main()
