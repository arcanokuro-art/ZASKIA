"""Managed model-directory IO and conservative partial cleanup via native ABI."""
from pathlib import Path
import tempfile
import unittest
import os
from rust_core_client import Core

class ModelStorageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-model-storage-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def file(self,name,data=b'data'):
        path=self.root/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data);return path
    def test_ensure_size_missing_and_empty_path(self):
        path=self.root/'nested/models'
        self.assertEqual(self.core.call('modelStorage.size',path=str(path)),0)
        self.assertEqual(self.core.call('modelStorage.ensure',path=str(path)),str(path))
        self.file('nested/models/one',b'12');self.file('nested/models/deep/two',b'345')
        self.assertEqual(self.core.call('modelStorage.size',path=str(path)),5)
        for op in ['ensure','size']:
            with self.assertRaisesRegex(RuntimeError,'model_storage_path'):self.core.call('modelStorage.'+op,path='')
    def test_cleanup_only_managed_patterns_and_preserves_final_files(self):
        revision='Ab'*20
        managed=['imports/model-test/a.part',f'owner--repo/{revision}/weights/model.GGUF.PART',f'a---b/{revision}/m.part']
        unmanaged=['unrelated.part','imports/model-/a.part','imports/model-test/.part','imports/model-test/nested/a.part',f'--repo/{revision}/a.part',f'owner--/{revision}/a.part','owner--repo/main/a.part',f'owner--repo/{revision}/model.gguf']
        for name in managed+unmanaged:self.file(name)
        count=self.core.call('modelStorage.clearPartial',roots=[str(self.root),str(self.root),''])
        self.assertEqual(count,len(managed))
        for name in managed:self.assertFalse((self.root/name).exists(),name)
        for name in unmanaged:self.assertTrue((self.root/name).exists(),name)
    def test_nested_roots_apply_their_own_managed_path_policy(self):
        file=self.file('nested/imports/model-test/a.part')
        count=self.core.call('modelStorage.clearPartial',roots=[str(self.root),str(self.root/'nested')])
        self.assertEqual(count,1);self.assertFalse(file.exists())
    @unittest.skipIf(os.name=='nt','POSIX symlink fixture')
    def test_links_are_not_counted_or_followed(self):
        outside=self.root/'outside';outside.mkdir();(outside/'secret.part').write_bytes(b'outside')
        models=self.root/'models';models.mkdir()
        (models/'link').symlink_to(outside,target_is_directory=True)
        (models/'imports').mkdir();(models/'imports/model-a').mkdir()
        (models/'imports/model-a/file.part').symlink_to(outside/'secret.part')
        self.assertEqual(self.core.call('modelStorage.size',path=str(models)),0)
        self.assertEqual(self.core.call('modelStorage.clearPartial',roots=[str(models)]),0)
        self.assertEqual((outside/'secret.part').read_bytes(),b'outside')

    @unittest.skipIf(os.name=='nt','POSIX flock fixture')
    def test_active_partial_is_preserved_until_writer_releases(self):
        import fcntl
        file=self.file('imports/model-test/model.gguf.part')
        with file.open('r+b') as handle:
            fcntl.flock(handle,fcntl.LOCK_EX|fcntl.LOCK_NB)
            self.assertEqual(self.core.call('modelStorage.clearPartial',roots=[str(self.root)]),0)
            with self.assertRaisesRegex(RuntimeError,'transfer_busy'):
                self.core.call('downloadQueue.deletePartial',destination=str(file)[:-5])
            self.assertTrue(file.exists())
        self.assertEqual(self.core.call('modelStorage.clearPartial',roots=[str(self.root)]),1)

if __name__=='__main__':unittest.main()
