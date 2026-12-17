import base64
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import zipfile

HERE = Path(__file__).resolve().parents[1]
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))


def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


config_module = module('orbit_config', 'config.py')
archive = module('orbit_archive', 'archive.py')
signing = module('orbit_signing', 'signing-entitlements.py')
profiles = module('orbit_profiles', 'profiles.py')
testflight = module('orbit_testflight', 'testflight-group.py')
simulators = module('orbit_simulators', 'simulators.py')
TEAM = '2ZNGF24932'
GROUP = 'group.dev.rudek.orbit'
ICLOUD = 'iCloud.dev.rudek.orbit'
BUNDLE_IDS = ['dev.rudek.orbit', 'dev.rudek.orbit.widgets',
              'dev.rudek.orbit.watchkitapp', 'dev.rudek.orbit.watchkitapp.widgets']


def current_profile(bundle_id):
    """Entitlements shaped like the App Store profiles issued on 2026-12-12."""
    entitlements = {
        'application-identifier': f'{TEAM}.{bundle_id}', 'get-task-allow': False,
        'com.apple.developer.team-identifier': TEAM, 'beta-reports-active': True,
        'com.apple.security.application-groups': [],
    }
    if bundle_id in ('dev.rudek.orbit', 'dev.rudek.orbit.widgets', 'dev.rudek.orbit.watchkitapp',
                     'dev.rudek.orbit.watchkitapp.widgets'):
        entitlements.update({
            'com.apple.developer.healthkit': True,
            'com.apple.developer.healthkit.access': ['health-records'],
            'com.apple.developer.healthkit.background-delivery': True,
        })
    if bundle_id in ('dev.rudek.orbit', 'dev.rudek.orbit.watchkitapp'):
        entitlements.update({
            'com.apple.developer.icloud-services': '*',
            'com.apple.developer.icloud-container-identifiers': [],
        })
    if bundle_id == 'dev.rudek.orbit':
        entitlements.update({
            'aps-environment': 'production', 'com.apple.developer.siri': True,
            'com.apple.developer.homekit': True,
            'com.apple.developer.nfc.readersession.formats': ['NDEF', 'TAG', 'PACE'],
            'com.apple.developer.usernotifications.time-sensitive': True,
            'com.apple.developer.networking.wifi-info': True,
            'com.apple.developer.associated-domains': '*',
        })
    return entitlements


def assigned_profile(bundle_id):
    entitlements = current_profile(bundle_id)
    entitlements['com.apple.security.application-groups'] = [GROUP]
    if 'com.apple.developer.icloud-container-identifiers' in entitlements:
        entitlements['com.apple.developer.icloud-container-identifiers'] = [ICLOUD]
    return entitlements


class ConfigTests(unittest.TestCase):
    def test_orbit_identity(self):
        config = config_module.load()
        self.assertEqual(config['bundle_ids'], BUNDLE_IDS)
        self.assertEqual((config['team_id'], config['app_group'], config['display_name']),
                         (TEAM, GROUP, 'Orbit'))
        self.assertEqual((config['asc_app_id'], config['asc_app_name'], config['testflight_group']),
                         ('6846502728', 'Orbit Personal OS', 'Orbit Internal'))
        self.assertEqual(config_module.marketing_version(), '0.1.0')

    def test_project_targets_match_config(self):
        project = (REPO / 'project.yml').read_text()
        config = config_module.load()
        bundle_ids = re.findall(r'PRODUCT_BUNDLE_IDENTIFIER: (\S+)', project)
        entitlements = re.findall(r'CODE_SIGN_ENTITLEMENTS: (\S+)', project)
        self.assertEqual(sorted(bundle_ids), sorted(config['bundle_ids']))
        self.assertEqual(sorted(entitlements), sorted(config['entitlements'].values()))
        self.assertEqual(re.findall(r'DEVELOPMENT_TEAM: (\S+)', project), [TEAM])
        self.assertEqual(set(re.findall(r'CFBundleDisplayName: (.+)', project)), {'Orbit'})

    def test_marketing_version_must_be_single_and_numeric(self):
        with tempfile.TemporaryDirectory() as tmp:
            for text in ('MARKETING_VERSION: 0.1.0\n  MARKETING_VERSION: 0.2.0\n',
                         'MARKETING_VERSION: beta\n', 'name: Orbit\n'):
                Path(tmp, 'project.yml').write_text(text)
                with self.subTest(text=text), self.assertRaises(ValueError):
                    config_module.marketing_version(tmp)
            Path(tmp, 'project.yml').write_text('    MARKETING_VERSION: "1.2"\n')
            self.assertEqual(config_module.marketing_version(tmp), '1.2')


class EntitlementTests(unittest.TestCase):
    def setUp(self):
        self.config = config_module.load()

    def test_every_target_shares_the_app_group(self):
        for bundle_id in BUNDLE_IDS:
            required = signing.required_entitlements(self.config, bundle_id)
            self.assertEqual(required['com.apple.security.application-groups'], [GROUP])

    def test_main_app_capabilities(self):
        required = signing.required_entitlements(self.config, 'dev.rudek.orbit')
        self.assertEqual(required['com.apple.developer.icloud-container-identifiers'], [ICLOUD])
        self.assertEqual(required['com.apple.developer.icloud-services'], ['CloudKit'])
        self.assertEqual(required['aps-environment'], 'production')
        self.assertEqual(required['com.apple.developer.nfc.readersession.formats'], ['TAG'])
        for key in ('healthkit', 'healthkit.background-delivery', 'siri', 'homekit',
                    'usernotifications.time-sensitive', 'networking.wifi-info'):
            self.assertIs(required[f'com.apple.developer.{key}'], True, key)
        self.assertNotIn('com.apple.developer.associated-domains', required)

    def test_health_targets(self):
        watch = signing.required_entitlements(self.config, 'dev.rudek.orbit.watchkitapp')
        self.assertIs(watch['com.apple.developer.healthkit'], True)
        self.assertEqual(watch['com.apple.developer.icloud-container-identifiers'], [ICLOUD])
        self.assertNotIn('aps-environment', watch)
        widgets = signing.required_entitlements(self.config, 'dev.rudek.orbit.widgets')
        self.assertEqual(widgets, {'com.apple.developer.healthkit': True, 'com.apple.developer.healthkit.access': [],
                                   'com.apple.security.application-groups': [GROUP]})
        complication = signing.required_entitlements(self.config, 'dev.rudek.orbit.watchkitapp.widgets')
        self.assertEqual(complication, {'com.apple.developer.healthkit': True, 'com.apple.developer.healthkit.access': [],
                                        'com.apple.security.application-groups': [GROUP]})

    def test_profiles_without_assigned_group_and_container_are_named(self):
        missing = {bundle_id: signing.missing_permissions(
            current_profile(bundle_id), signing.required_entitlements(self.config, bundle_id))
            for bundle_id in BUNDLE_IDS}
        self.assertEqual(missing['dev.rudek.orbit.widgets'], ['com.apple.security.application-groups'])
        self.assertEqual(missing['dev.rudek.orbit'], [
            'com.apple.developer.icloud-container-identifiers', 'com.apple.security.application-groups'])

    def test_profiles_with_assigned_group_and_container_permit_everything(self):
        for bundle_id in BUNDLE_IDS:
            with self.subTest(bundle_id=bundle_id):
                self.assertEqual(signing.missing_permissions(
                    assigned_profile(bundle_id), signing.required_entitlements(self.config, bundle_id)), [])

    def test_permits(self):
        self.assertTrue(signing.permits('*', ['CloudKit']))
        self.assertTrue(signing.permits([f'{TEAM}.*'], f'{TEAM}.dev.rudek.orbit'))
        self.assertTrue(signing.permits(['Development', 'Production'], 'Production'))
        self.assertFalse(signing.permits([], [GROUP]))
        self.assertFalse(signing.permits('production', 'development'))
        self.assertFalse(signing.permits(False, True))

    def test_signed_entitlements_must_match(self):
        required = signing.required_entitlements(self.config, 'dev.rudek.orbit.widgets')
        signed = {**required, 'application-identifier': f'{TEAM}.dev.rudek.orbit.widgets',
                  'com.apple.developer.team-identifier': TEAM, 'get-task-allow': False}
        signing.validate_entitlements(signed, required, 'dev.rudek.orbit.widgets', TEAM)
        for change in ({'com.apple.security.application-groups': []}, {'get-task-allow': True},
                       {'com.apple.developer.team-identifier': 'AAAAAAAAAA'},
                       {'application-identifier': f'{TEAM}.dev.rudek.orbit'}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                signing.validate_entitlements({**signed, **change}, required, 'dev.rudek.orbit.widgets', TEAM)

    def test_ipa_bundles_include_watch_app_and_its_extension(self):
        names = {
            'Payload/Orbit.app/Info.plist': 'Payload/Orbit.app',
            'Payload/Orbit.app/PlugIns/OrbitWidgets.appex/Info.plist': 'Payload/Orbit.app/PlugIns/OrbitWidgets.appex',
            'Payload/Orbit.app/Watch/OrbitWatch.app/Info.plist': 'Payload/Orbit.app/Watch/OrbitWatch.app',
            'Payload/Orbit.app/Watch/OrbitWatch.app/PlugIns/OrbitWatchWidgets.appex/Info.plist':
                'Payload/Orbit.app/Watch/OrbitWatch.app/PlugIns/OrbitWatchWidgets.appex',
            'Payload/Orbit.app/Frameworks/X.framework/Info.plist': None,
            'Payload/Orbit.app/Base.lproj/Other.app/Info.plist': None,
            'Payload/Orbit.app/Watch/Info.plist': None,
            'Orbit.app/Info.plist': None,
        }
        for name, expected in names.items():
            with self.subTest(name=name):
                result = signing.ipa_bundle(name)
                self.assertEqual(result and str(result), expected)


class ArchiveTests(unittest.TestCase):
    def test_bundles_find_the_nested_watch_app(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp, 'Products/Applications/Orbit.app')
            paths = {'': 'dev.rudek.orbit', 'PlugIns/OrbitWidgets.appex': 'dev.rudek.orbit.widgets',
                     'Watch/OrbitWatch.app': 'dev.rudek.orbit.watchkitapp',
                     'Watch/OrbitWatch.app/PlugIns/OrbitWatchWidgets.appex': 'dev.rudek.orbit.watchkitapp.widgets'}
            for path, bundle_id in paths.items():
                (app / path).mkdir(parents=True, exist_ok=True)
                (app / path / 'Info.plist').write_bytes(plistlib.dumps(
                    {'CFBundleIdentifier': bundle_id, 'CFBundleDisplayName': 'Orbit'}))
            self.assertEqual(archive.bundles(tmp)[0], app)
            archive.validate(tmp, BUNDLE_IDS, 'Orbit')
            with self.assertRaises(ValueError):
                archive.validate(tmp, BUNDLE_IDS[:-1])
            with self.assertRaises(ValueError):
                archive.validate(tmp, BUNDLE_IDS, 'Other')


class ProfileZipTests(unittest.TestCase):
    def zip_of(self, entries):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, 'w') as archive:
            for name in entries:
                archive.writestr(name, b'profile')
        return buffer.getvalue()

    def test_both_zips_are_merged(self):
        with tempfile.TemporaryDirectory() as tmp:
            os.environ.update({
                'IOS_CERTIFICATE_P12_BASE64': base64.b64encode(b'p12').decode(),
                'ONE': base64.b64encode(self.zip_of(['a.mobileprovision'])).decode(),
                'TWO': base64.b64encode(self.zip_of(['dir/b.mobileprovision'])).decode(),
            })
            profiles.main(tmp, 'ONE', 'TWO')
            self.assertEqual(sorted(p.name for p in Path(tmp, 'profiles').iterdir()),
                             ['a.mobileprovision', 'b.mobileprovision'])

    def test_unsafe_or_duplicate_entries_fail(self):
        for entries in (['../a.mobileprovision'], ['a.txt'], ['a.mobileprovision', 'x/a.mobileprovision']):
            with self.subTest(entries=entries), tempfile.TemporaryDirectory() as tmp:
                with self.assertRaises(ValueError):
                    profiles.extract(self.zip_of(entries), Path(tmp))


class TestFlightGroupTests(unittest.TestCase):
    def test_token_is_an_es256_jwt_openssl_can_verify(self):
        with tempfile.TemporaryDirectory() as tmp:
            key, public = Path(tmp, 'key.p8'), Path(tmp, 'public.pem')
            subprocess.run(['openssl', 'genpkey', '-algorithm', 'EC', '-pkeyopt', 'ec_paramgen_curve:P-256',
                            '-out', str(key)], check=True, capture_output=True)
            subprocess.run(['openssl', 'pkey', '-in', str(key), '-pubout', '-out', str(public)],
                           check=True, capture_output=True)
            header, claims, signature = testflight.token('ABCDEFGHIJ', 'issuer', key, now=1000).split('.')
            decode = lambda part: base64.urlsafe_b64decode(part + '=' * (-len(part) % 4))
            self.assertEqual(json.loads(decode(header))['kid'], 'ABCDEFGHIJ')
            self.assertEqual(json.loads(decode(claims))['exp'], 2200)
            raw = decode(signature)
            self.assertEqual(len(raw), 64)
            der_int = lambda value: (b'\x02' + bytes([len(value)]) + value) if value[0] < 0x80 else (
                b'\x02' + bytes([len(value) + 1]) + b'\0' + value)
            r, s = (der_int(raw[:32].lstrip(b'\0')), der_int(raw[32:].lstrip(b'\0')))
            Path(tmp, 'sig').write_bytes(b'\x30' + bytes([len(r + s)]) + r + s)
            Path(tmp, 'msg').write_bytes(f'{header}.{claims}'.encode())
            subprocess.run(['openssl', 'dgst', '-sha256', '-verify', str(public), '-signature',
                            str(Path(tmp, 'sig')), str(Path(tmp, 'msg'))], check=True, capture_output=True)

    def test_internal_group_with_all_builds_skips_the_wait(self):
        calls = []

        class Client:
            def __init__(self, *args):
                pass

            def request(self, path, method='GET', body=None):
                calls.append(path)
                if path.startswith('betaGroups?'):
                    return {'data': [{'id': 'g', 'attributes': {'isInternalGroup': True,
                                                                'hasAccessToAllBuilds': True}}]}
                return {'data': []}

        env = {'APP_CONFIG': json.dumps({'asc_app_id': '1', 'testflight_group': 'Team'}),
               'ASC_KEY_ID': 'K', 'ASC_ISSUER_ID': 'I', 'ASC_PRIVATE_KEY_BASE64': '',
               'MARKETING_VERSION': '1.0', 'BUILD_NUMBER': '7'}
        with mock.patch.dict(os.environ, env), mock.patch.object(testflight, 'Client', Client), \
                mock.patch.object(testflight, 'wait_for_build', side_effect=AssertionError('waited')), \
                contextlib.redirect_stdout(io.StringIO()):
            testflight.main()
        self.assertFalse(any(path.startswith('builds') or 'relationships/builds' in path for path in calls))
        self.assertTrue(any(path.startswith('users?') for path in calls))

    def test_group_without_all_builds_gets_the_processed_build(self):
        self.assertFalse(testflight.gets_every_build({'attributes': {'isInternalGroup': True}}))
        calls = []

        class Client:
            def request(self, *args):
                calls.append(args)

        with contextlib.redirect_stdout(io.StringIO()):
            testflight.add_build(Client(), {'id': 'g', 'attributes': {}}, 'b')
        self.assertEqual(calls[0][0], 'betaGroups/g/relationships/builds')


class SimulatorTests(unittest.TestCase):
    def test_picks_newest_iphone_duo_and_watch(self):
        devicetypes = [{'name': name, 'identifier': name.replace(' ', '-')} for name in (
            'iPhone 17 Pro', 'iPhone 18 Pro', 'iPhone 18 Pro Max', 'iPhone Duo', 'iPad Pro 13-inch (M5)',
            'Apple Watch Series 12 (46mm)', 'Apple Watch Ultra 4 (49mm)')]
        runtimes = [
            {'platform': 'iOS', 'version': '27.2', 'identifier': 'ios-27-2', 'isAvailable': True,
             'supportedDeviceTypes': devicetypes[:3] + devicetypes[4:5]},
            {'platform': 'iOS', 'version': '27.2', 'identifier': 'ios-27-2-duo', 'isAvailable': True,
             'supportedDeviceTypes': devicetypes[3:4]},
            {'platform': 'iOS', 'version': '27.0', 'identifier': 'ios-27-0', 'isAvailable': True,
             'supportedDeviceTypes': devicetypes[:1]},
            {'platform': 'watchOS', 'version': '27.2', 'identifier': 'watch-27-2', 'isAvailable': True,
             'supportedDeviceTypes': devicetypes[5:]},
        ]
        self.assertEqual(simulators.choose(devicetypes, runtimes), [
            'iphone|iPhone-18-Pro|ios-27-2|iOS', 'iphone-duo|iPhone-Duo|ios-27-2-duo|iOS',
            'watch|Apple-Watch-Series-12-(46mm)|watch-27-2|watchOS'])

    def test_without_a_duo_runtime_the_duo_is_skipped(self):
        devicetypes = [{'name': 'iPhone 17 Pro', 'identifier': 'p'}, {'name': 'iPhone Duo', 'identifier': 'd'}]
        runtimes = [{'platform': 'iOS', 'version': '27.0', 'identifier': 'ios', 'isAvailable': True,
                     'supportedDeviceTypes': devicetypes[:1]}]
        self.assertEqual(simulators.choose(devicetypes, runtimes), ['iphone|p|ios|iOS'])

class RenderSummaryTests(unittest.TestCase):
    def test_names_cannot_add_markdown(self):
        render_summary = module('orbit_render_summary', 'render-summary.py')
        with tempfile.TemporaryDirectory() as output:
            name = 'first\n## Second heading | `x`'
            (Path(output) / f'{name}-systemSmall.png').write_bytes(b'')
            (Path(output) / 'weather-systemSmall.png').write_bytes(b'')
            (Path(output) / 'weather-systemMedium.png').write_bytes(b'')
            text = render_summary.summary('docs/examples\n# Injected', output)
        lines = text.splitlines()
        self.assertFalse(any(line.startswith('#') and not line.startswith('### Widget renders') for line in lines))
        self.assertIn('### Widget renders of docs/examples \\# Injected', lines)
        self.assertIn('| first \\#\\# Second heading \\| \\`x\\` | yes | missing | missing | missing | missing | missing |', lines)
        self.assertIn('| weather | yes | yes | missing | missing | missing | missing |', lines)

    def test_local_runs_name_the_output_instead_of_the_artifact(self):
        render_summary = module('orbit_render_summary', 'render-summary.py')
        self.assertIn('gh run download 42 -n widget-renders', render_summary.summary('docs/examples', 'out', '42'))
        local = render_summary.summary('docs/examples', 'build/widget-renders')
        self.assertNotIn('gh run download', local)
        self.assertIn('in `build/widget-renders`.', local)


if __name__ == '__main__':
    unittest.main()
