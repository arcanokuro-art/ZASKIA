"""Managed environment records/plans without installing external packages."""
from pathlib import Path
import tempfile
import unittest
from rust_core_client import Core
class EngineStorageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-engine-storage-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def call(self,operation,**extra):return self.core.call('engineStorage.'+operation,path=str(self.root),kind='comfy',**extra)
    def create(self):return Path(self.call('createBuild'))
    def active(self,path,version):return dict(directory=path.name,version=version,revision='a'*40)
    def test_publish_then_rollback_preserves_environments_and_neighbor(self):
        first=self.create();a=self.active(first,'v1.0.0');self.call('publish',data={'active':a})
        neighbor=self.root/'comfy/installation.json.tmp';neighbor.write_bytes(b'keep')
        second=self.create();b=self.active(second,'v2.0.0');self.call('publish',data={'active':b,'previous':a})
        self.call('rollback');self.assertEqual(self.call('read')['active'],a)
        self.assertTrue(first.exists());self.assertTrue(second.exists());self.assertEqual(neighbor.read_bytes(),b'keep')
    def test_failed_or_stale_publication_never_replaces_active(self):
        first=self.create();a=self.active(first,'v1');self.call('publish',data={'active':a})
        second=self.create()
        with self.assertRaisesRegex(RuntimeError,'engine_changed'):self.call('publish',data={'active':self.active(second,'v2')})
        self.assertEqual(self.call('read')['active'],a)
        self.assertTrue(self.call('discardBuild',build=str(second)))
        with self.assertRaisesRegex(RuntimeError,'engine_build_active'):self.call('discardBuild',build=str(first))
        self.assertTrue(first.exists())
    def test_pinned_plan_uses_exact_revision_private_venv_and_cpu_dependencies(self):
        build=self.create();plan=self.call('comfyPlan',build=str(build),revision='a'*40)
        self.assertEqual(plan[2]['arguments'],['fetch','--depth','1','origin','a'*40])
        self.assertIn('venv',plan[4]['arguments']);self.assertIn('https://download.pytorch.org/whl/cpu',plan[5]['arguments'])
        self.assertTrue(plan[5]['executable'].endswith('/venv/bin/python'))
        with self.assertRaisesRegex(RuntimeError,'engine_revision'):self.call('comfyPlan',build=str(build),revision='main')
    def test_unowned_build_and_traversal_pointer_are_rejected(self):
        outside=self.root/'unowned';outside.mkdir()
        with self.assertRaisesRegex(RuntimeError,'engine_build'):self.call('discardBuild',build=str(outside))
        bad=dict(directory='../unowned',version='v1',revision='a'*40)
        with self.assertRaisesRegex(RuntimeError,'engine_pointer'):self.call('publish',data={'active':bad})
        self.assertTrue(outside.exists());self.assertIsNone(self.call('read'))
    def test_component_copy_is_owned_and_preserves_existing_and_partial_neighbors(self):
        source=self.root/'weights.safetensors';source.write_bytes(b'fixture weights')
        target=Path(self.call('importComponent',component='checkpoints',source=str(source)))
        self.assertEqual(target.read_bytes(),source.read_bytes());self.assertTrue(target.is_relative_to(self.root/'comfy/models/models/checkpoints'))
        with self.assertRaisesRegex(RuntimeError,'engine_component_exists'):
            self.call('importComponent',component='checkpoints',source=str(source))
        self.assertEqual(source.read_bytes(),b'fixture weights');self.assertFalse(list(target.parent.glob('.zaskia-component-*')))
    def test_tar_listing_rejects_escaping_links_and_special_files(self):
        self.assertTrue(self.call('validateTarListing',listing='-rwxr-xr-x root/root 1 2026-01-01 bin/ollama\n'))
        for listing in ['lrwxrwxrwx root/root 0 now lib/link -> ../../outside','lrwxrwxrwx root/root 0 now lib/link -> /outside','crw------- root/root 0 now device']:
            with self.assertRaisesRegex(RuntimeError,'engine_archive'):self.call('validateTarListing',listing=listing)
if __name__=='__main__':unittest.main()
