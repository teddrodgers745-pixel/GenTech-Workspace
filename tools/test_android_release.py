"""Offline checks for the production Android release policy."""
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from tools import android_release as release


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.baseline = release.Apk(13, release.RELEASE_CERTIFICATE)
        self.next = release.Apk(14, release.RELEASE_CERTIFICATE)
        self.debug = release.Apk(14, 'd' * 64)

    def test_verified_upgrade(self):
        release.verify_release(self.baseline)
        release.verify_upgrade(self.baseline, self.next)

    def test_same_wrong_certificate_is_not_a_release(self):
        with self.assertRaisesRegex(ValueError, 'Unexpected'):
            release.verify_upgrade(release.Apk(13, self.debug.certificate), self.debug)

    def test_reject_older_series_and_non_increasing_version(self):
        with self.assertRaisesRegex(ValueError, 'predates'):
            release.verify_release(release.Apk(12, self.baseline.certificate))
        for candidate in (self.baseline, self.next):
            with self.assertRaisesRegex(ValueError, 'increase'):
                release.verify_upgrade(self.next, candidate)

    def test_untrusted_baseline_never_prompts_for_a_key(self):
        with patch.object(release, 'inspect', side_effect=[self.next, self.debug]), \
                patch.object(release.subprocess, 'run') as signer:
            with self.assertRaisesRegex(ValueError, 'Unexpected'):
                release.sign(SimpleNamespace(source='ci.apk', previous='bad.apk'))
            signer.assert_not_called()

    def test_no_publication_on_signer_mismatch(self):
        with TemporaryDirectory() as folder:
            output = Path(folder) / 'release.apk'
            args = SimpleNamespace(source='ci.apk', previous='old.apk',
                                   alias='fixture', keystore='fixture.p12', output=output)
            def stage(command, **kwargs):
                Path(command[command.index('--out') + 1]).write_bytes(b'fixture')
            with patch.object(release, 'inspect', side_effect=[
                    self.debug, self.baseline, release.Apk(14, 'a' * 64)]), \
                    patch.object(release.subprocess, 'run', side_effect=stage):
                with self.assertRaisesRegex(ValueError, 'certificates differ'):
                    release.sign(args)
            self.assertFalse(output.exists())


if __name__ == '__main__':
    unittest.main()
