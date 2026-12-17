from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_orbit import module

healthkit = module('orbit_healthkit_types', 'healthkit_types.py')

DECLARATION = 'HK_EXTERN HKQuantityTypeIdentifier const {} API_AVAILABLE(ios(8.0));\n'
# Every SDK declares this one, and the bindings exclude it: the check refuses an SDK without identifiers.
BASE = 'HKQuantityTypeIdentifierBase'


class SinceTests(unittest.TestCase):
    def check(self, sdk_version, declared, unsupported):
        """Exit status and output of the check against an SDK of that version (None: no SDKSettings.json)."""
        with tempfile.TemporaryDirectory() as root:
            sdk = Path(root) / 'iPhoneSimulator.sdk'
            headers = sdk / 'System/Library/Frameworks/HealthKit.framework/Headers'
            headers.mkdir(parents=True)
            (headers / 'HKTypeIdentifiers.h').write_text(''.join(DECLARATION.format(name) for name in [BASE, *declared]))
            if sdk_version:
                (sdk / 'SDKSettings.json').write_text(json.dumps({'Version': sdk_version}))
            bindings = Path(root) / 'data-bindings.json'
            unsupported = [*unsupported, {'reason': 'base', 'identifiers': [BASE]}]
            bindings.write_text(json.dumps({'quantities': [], 'categories': [], 'sources': [], 'unsupported': unsupported}))
            output = io.StringIO()
            with redirect_stdout(output), self.assertRaises(SystemExit) as result:
                healthkit.main(str(headers), str(bindings))
            return result.exception.code, output.getvalue()

    def test_an_identifier_newer_than_the_sdk_may_be_missing(self):
        unsupported = [{'reason': 'new', 'since': '27.3', 'identifiers': ['HKQuantityTypeIdentifierNew']}]
        self.assertEqual(self.check('27.1', [], unsupported)[0], 0)
        self.assertEqual(self.check('27.3', ['HKQuantityTypeIdentifierNew'], unsupported)[0], 0)

    def test_it_must_exist_from_its_version_on(self):
        unsupported = [{'reason': 'new', 'since': '27.3', 'identifiers': ['HKQuantityTypeIdentifierNew']}]
        for version in ('27.3', '28.0', None):
            with self.subTest(version=version):
                status, output = self.check(version, [], unsupported)
                self.assertEqual(status, 1)
                self.assertIn('HKQuantityTypeIdentifierNew is not in the SDK', output)

    def test_an_exclusion_without_since_stays_strict(self):
        unsupported = [{'reason': 'old', 'identifiers': ['HKQuantityTypeIdentifierOld']}]
        status, output = self.check('27.1', [], unsupported)
        self.assertEqual(status, 1)
        self.assertIn('HKQuantityTypeIdentifierOld is not in the SDK', output)

    def test_an_sdk_identifier_still_needs_a_key_or_an_exclusion(self):
        unsupported = [{'reason': 'new', 'since': '27.3', 'identifiers': ['HKQuantityTypeIdentifierNew']}]
        status, output = self.check('27.1', ['HKQuantityTypeIdentifierOther'], unsupported)
        self.assertEqual(status, 1)
        self.assertIn('HKQuantityTypeIdentifierOther is neither read nor excluded', output)


if __name__ == '__main__':
    unittest.main()
