"""Cleanup fixtures use only disposable directories; never invoke package removal."""
import os,tempfile,unittest
from pathlib import Path
from rust_core_client import Core
class UninstallTests(unittest.TestCase):
    def setUp(self):
        t=tempfile.TemporaryDirectory(prefix='zaskia-cleanup-fixture-');self.addCleanup(t.cleanup)
        self.root=Path(t.name).resolve();self.core=Core()
    def discover(self,private=(),models=(),backups=(),home=''):
        return self.core.call('uninstall.discover',privateRoots=list(map(str,private)),modelRoots=list(map(str,models)),backupRoots=list(map(str,backups)),home=str(home))
    def erase(self,plan):return self.core.call('uninstall.erase',plan=plan)
    def directory(self,name):p=self.root/name;p.mkdir(parents=True);return p
    def test_managed_cleanup_preserves_shared_originals_and_neighbors(self):
        private=self.directory('private');cache=self.directory('cache');shared=self.directory('shared')
        original=shared/'original.gguf';original.write_text('keep')
        (private/'chat.json').write_text('remove')
        imported=self.directory('shared/imports/model-Abc123');(imported/'copy.gguf').write_text('remove')
        revision=self.directory('shared/Owner--Model/'+'a'*40);(revision/'file.part').write_text('remove')
        backup=shared/'ZASKIA-123.zaskia';backup.write_text('remove')
        temp=self.directory('shared/.zaskia-backup-Abc123');(temp/'archive').write_text('remove')
        notes=self.directory('shared/.zaskia-backup-Personal');(notes/'notes.txt').write_text('keep')
        plan=self.discover([private,cache],[shared],[shared]);self.assertNotIn(str(shared),plan['paths'])
        self.erase(plan);self.erase(plan)
        for path in [private,cache,imported,revision,backup,temp]:self.assertFalse(path.exists())
        self.assertEqual(original.read_text(),'keep');self.assertEqual((notes/'notes.txt').read_text(),'keep')
    def test_root_home_and_direct_links_rejected(self):
        with self.assertRaisesRegex(RuntimeError,'uninstall_shared_root'):self.discover([Path(self.root.anchor)])
        home=self.directory('home')
        with self.assertRaisesRegex(RuntimeError,'uninstall_shared_root'):self.discover([home],home=home)
        if os.name!='nt':
            link=self.root/'alias';link.symlink_to(home,target_is_directory=True)
            with self.assertRaisesRegex(RuntimeError,'uninstall_link'):self.discover([link])
    @unittest.skipIf(os.name=='nt','symlinks may require elevation')
    def test_nested_links_preserve_targets_and_changed_ancestor_refuses(self):
        outside=self.directory('outside');(outside/'keep').write_text('keep')
        private=self.directory('private');(private/'linked').symlink_to(outside,target_is_directory=True)
        self.erase(self.discover([private]));self.assertEqual((outside/'keep').read_text(),'keep')
        parent=self.directory('parent');target=self.directory('parent/app');plan=self.discover([target])
        target.rmdir();parent.rmdir();parent.symlink_to(outside,target_is_directory=True)
        with self.assertRaisesRegex(RuntimeError,'uninstall_changed'):self.erase(plan)
    def test_replacement_root_and_backup_file_refused(self):
        private=self.directory('private');plan=self.discover([private]);private.rename(self.root/'old-private');private.mkdir()
        (private/'personal').write_text('keep')
        with self.assertRaisesRegex(RuntimeError,'uninstall_changed'):self.erase(plan)
        self.assertEqual((private/'personal').read_text(),'keep')
        backup=self.root/'ZASKIA-1.zaskia';backup.write_text('before');plan=self.discover(backups=[self.root]);backup.rename(self.root/'old-backup');backup.write_text('keep')
        with self.assertRaisesRegex(RuntimeError,'uninstall_changed'):self.erase(plan)
        self.assertEqual(backup.read_text(),'keep')
    def test_nested_private_roots_deduplicate(self):
        parent=self.directory('private');child=self.directory('private/cache')
        plan=self.discover([child,parent]);self.assertEqual(plan['paths'],[str(parent)]);self.erase(plan)
if __name__=='__main__':unittest.main()
