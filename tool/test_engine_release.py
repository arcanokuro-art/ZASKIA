"""Managed engine release data validation, with no package download or execution."""
import unittest
from rust_core_client import Core
class EngineReleaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def test_comfy_requires_pinned_commit_after_safe_tag(self):
        release={'tag_name':'v1.2.3-rc.1'}
        value=self.core.call('engineRelease.inspect',kind='comfy',release=release)
        self.assertTrue(value['commitPath'].endswith('/v1.2.3-rc.1'))
        value=self.core.call('engineRelease.inspect',kind='comfy',release=release,commit={'sha':'a'*40})
        self.assertEqual(value['revision'],'a'*40)
        with self.assertRaisesRegex(RuntimeError,'engine_revision'):self.core.call('engineRelease.inspect',kind='comfy',release=release,commit={'sha':'main'})
    def test_ollama_requires_exact_origin_size_and_published_digest(self):
        asset=dict(name='ollama-linux-amd64.tar.zst',digest='sha256:'+'a'*64,size=123,
            browser_download_url='https://github.com/ollama/ollama/releases/download/v1.2.3/ollama-linux-amd64.tar.zst')
        release=dict(tag_name='v1.2.3',assets=[asset])
        value=self.core.call('engineRelease.inspect',kind='ollama',release=release)
        self.assertEqual((value['sha256'],value['bytes']),('a'*64,123))
        for changed,error in [(dict(asset,digest=''), 'engine_release_hash'),(dict(asset,browser_download_url='https://elsewhere.invalid/engine'), 'engine_release_origin')]:
            with self.assertRaisesRegex(RuntimeError,error):self.core.call('engineRelease.inspect',kind='ollama',release=dict(release,assets=[changed]))
    def test_unsafe_tags_fail_before_commit_lookup(self):
        for tag in ['main','v1.2.3/../../bad','v1.2.3\nunsafe','v1.2']:
            with self.assertRaisesRegex(RuntimeError,'engine_version'):self.core.call('engineRelease.inspect',kind='comfy',release={'tag_name':tag})
if __name__=='__main__':unittest.main()
