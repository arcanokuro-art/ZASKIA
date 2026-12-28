"""Release selection is pure data; no installer is downloaded or executed."""
import unittest
from rust_core_client import Core
class UpdateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def test_numeric_versions_are_strict_and_ordered(self):
        for a,b,expected in [('0.42.0','0.41.0',True),('1.0.0','0.99.99',True),('0.41.0','0.41.0',False),('0.9.0','0.10.0',False),('1.0.0-beta','0.1.0',False),('bad','0.1.0',False)]:
            self.assertEqual(self.core.call('updates.newer',a=a,b=b),expected)
    def test_selection_requires_newer_matching_trusted_release_asset(self):
        trusted='https://github.com/arcanokuro-art/ZASKIA/releases/download/v0.42.0/ZASKIA-linux-amd64.deb'
        release=dict(tag_name='v0.42.0',draft=False,assets=[dict(name='ZASKIA-linux-amd64.deb',browser_download_url=trusted)])
        def select(entries,system='linux'):return self.core.call('updates.select',entries=entries,version='0.41.0',system=system,architecture='x86-64')
        self.assertEqual(select([release]),dict(version='0.42.0',url=trusted))
        self.assertIsNone(select([dict(release,draft=True)]));self.assertIsNone(select([release],system='android'))
        bad=dict(release,assets=[dict(name='ZASKIA-linux-amd64.deb',browser_download_url='https://elsewhere.invalid/file.deb')])
        self.assertIsNone(select([bad]))
    def test_network_denied_before_connection(self):
        with self.assertRaisesRegex(RuntimeError,'network_disabled'):
            self.core.call('updates.check',allowNetwork=False,version='0.41.0',system='linux')
if __name__=='__main__':unittest.main()
