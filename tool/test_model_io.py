"""Model import/delete uses native file ownership, not Flutter file operations."""
from pathlib import Path
import os
import tempfile
import unittest
from rust_core_client import Core

class ModelIoTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-model-io-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def test_import_streams_owned_copy_and_rejects_bad_magic_without_residue(self):
        source=self.root/'source.gguf';data=b'GGUF'+bytes(range(256))*1024;source.write_bytes(data)
        models=self.root/'models'
        imported=Path(self.core.call('modelStorage.import',source=str(source),root=str(models)))
        self.assertNotEqual(imported,source);self.assertTrue(imported.is_relative_to(models/'imports'))
        self.assertEqual(imported.name,source.name);self.assertEqual(imported.read_bytes(),data);self.assertEqual(source.read_bytes(),data)
        source.write_bytes(b'bad magic')
        before=set(models.rglob('*'))
        with self.assertRaisesRegex(RuntimeError,'model_import_gguf'):self.core.call('modelStorage.import',source=str(source),root=str(models))
        self.assertEqual(set(models.rglob('*')),before)
    def test_delete_removes_only_confirmed_version_and_preserves_neighbors(self):
        target=self.root/'model.gguf';neighbor=self.root/'neighbor.gguf';target.write_bytes(b'GGUF1');neighbor.write_bytes(b'GGUF2')
        inspected=self.core.call('modelStorage.inspect',path=str(target))
        self.assertEqual(inspected['bytes'],5)
        replacement=self.root/'replacement';replacement.write_bytes(b'GGUF3');replacement.replace(target)
        with self.assertRaisesRegex(RuntimeError,'model_storage_changed'):self.core.call('modelStorage.delete',path=inspected['path'],receipt=inspected['receipt'])
        self.assertEqual(target.read_bytes(),b'GGUF3')
        current=self.core.call('modelStorage.inspect',path=str(target))
        self.assertTrue(self.core.call('modelStorage.delete',path=current['path'],receipt=current['receipt']))
        self.assertFalse(target.exists());self.assertEqual(neighbor.read_bytes(),b'GGUF2')
    def test_delete_plan_blocks_active_download_and_matches_selected_model(self):
        target=self.root/'model.gguf';target.write_bytes(b'GGUF')
        row=dict(destination=str(target),finished=False,running=False)
        with self.assertRaisesRegex(RuntimeError,'model_download_active'):self.core.call('modelStorage.deletePlan',path=str(target),rows=[row],selected='')
        row['finished']=True
        result=self.core.call('modelStorage.deletePlan',path=str(target),rows=[row,dict(row,destination=str(self.root/'other'))],selected=str(target))
        self.assertEqual(result,dict(matching=[0],unload=True))
    def test_single_file_policy_preserves_split_gguf_detection(self):
        for name,expected in [('normal.gguf',True),('a-00001-of-00020.gguf',False),('a-00001-of-00020.GGUF',False),('a-0001-of-00020.gguf',True),('a-00001-of-00020.gguf.extra',True)]:
            self.assertEqual(self.core.call('modelStorage.singleFile',name=name),expected)
    @unittest.skipIf(os.name=='nt','POSIX symlink fixture')
    def test_import_keeps_selected_alias_name_but_never_follows_linked_imports(self):
        source=self.root/'source.gguf';source.write_bytes(b'GGUFdata')
        alias=self.root/'alias.gguf';alias.symlink_to(source)
        imported=Path(self.core.call('modelStorage.import',source=str(alias),root=str(self.root/'models')))
        self.assertEqual(imported.name,'alias.gguf');self.assertEqual(imported.read_bytes(),b'GGUFdata')
        outside=self.root/'outside';outside.mkdir();models=self.root/'blocked';models.mkdir();(models/'imports').symlink_to(outside,target_is_directory=True)
        with self.assertRaisesRegex(RuntimeError,'model_storage_path'):self.core.call('modelStorage.import',source=str(source),root=str(models))
        self.assertEqual(list(outside.iterdir()),[])

    @unittest.skipIf(os.name=='nt','POSIX unlink permissions')
    def test_confirmed_readonly_file_can_be_removed_from_writable_folder(self):
        target=self.root/'readonly.gguf';target.write_bytes(b'GGUF');target.chmod(0o444)
        value=self.core.call('modelStorage.inspect',path=str(target))
        self.assertTrue(self.core.call('modelStorage.delete',path=value['path'],receipt=value['receipt']))
        self.assertFalse(target.exists())

if __name__=='__main__':unittest.main()
