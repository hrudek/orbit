from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_orbit import module, REPO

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


    def test_files_project_yml_bundles_need_the_simulator(self):
        project = paths.project_paths((REPO / 'project.yml').read_text())
        self.assertLessEqual({'docs/miniapp-format.md', 'docs/miniapp.schema.json'}, project)
        self.assertTrue(paths.needs_simulator('docs/miniapp-format.md', project))
        self.assertTrue(paths.needs_simulator('docs/miniapp.schema.json', project))
        self.assertFalse(paths.needs_simulator('docs/executor.md', project))


class ChangedPathTests(unittest.TestCase):
    def git(self, *args):
        subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', *args],
                       cwd=self.repo, check=True, capture_output=True)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self.tmp.name)
        self.git('init', '-q', '-b', 'main')
        self.git('config', 'core.quotePath', 'true')
        (self.repo / 'Orbit').mkdir()
        (self.repo / 'Orbit/Model.swift').write_text('struct Model {}\n' * 20)
        self.git('add', '.')
        self.git('commit', '-q', '-m', 'base')
        self.git('switch', '-q', '-c', 'change')

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_move_out_of_an_app_folder_lists_the_old_path(self):
        (self.repo / 'tools').mkdir()
        self.git('mv', 'Orbit/Model.swift', 'tools/Model.swift')
        self.git('commit', '-q', '-m', 'move')
        changed = paths.changed_paths('main', self.repo)
        self.assertEqual(sorted(changed), ['Orbit/Model.swift', 'tools/Model.swift'])
        self.assertTrue(any(paths.needs_simulator(path) for path in changed))

    def test_non_ascii_paths_come_unquoted(self):
        (self.repo / 'Orbit/Übersicht.swift').write_text('struct Übersicht {}\n')
        self.git('add', '.')
        self.git('commit', '-q', '-m', 'umlaut')
        self.assertEqual(paths.changed_paths('main', self.repo), ['Orbit/Übersicht.swift'])
        self.assertTrue(paths.needs_simulator('Orbit/Übersicht.swift'))


if __name__ == '__main__':
    unittest.main()
