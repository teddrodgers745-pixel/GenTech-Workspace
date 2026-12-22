import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

from tools.android_patch import configure_rustore


class StoreBuildTests(unittest.TestCase):
    def test_incomplete_configuration_fails_before_any_rewrite(self):
        for sku in ('', 'year', 'bad"sku'):
            with self.assertRaises(ValueError):
                configure_rustore(None, dict(RUSTORE_CONSOLE_ID='123',
                                             RUSTORE_MONTHLY=sku, RUSTORE_YEARLY='year'))

    def test_repeatable_separate_build(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            main = root / 'android/app/src/main'
            (main / 'res/values').mkdir(parents=True)
            (root / 'lib/core/access').mkdir(parents=True)
            manifest = main / 'AndroidManifest.xml'
            manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                                '<application><activity></activity></application></manifest>')
            (root / 'android/app/build.gradle.kts').write_text('minSdk = flutter.minSdkVersion')
            pub = root / 'pubspec.yaml'
            pub.write_text('name: test\ndependencies:\n')
            for _ in range(2):
                configure_rustore(root, dict(RUSTORE_CONSOLE_ID='123',
                                             RUSTORE_MONTHLY='month', RUSTORE_YEARLY='year'))
            ElementTree.parse(manifest)
            self.assertEqual(manifest.read_text().count('console_app_id_value'), 1)
            self.assertEqual(pub.read_text().count('flutter_rustore_pay:'), 1)
            self.assertIn("Plan.yearly: 'year'", (root / 'lib/core/access/billing_factory.dart').read_text())
