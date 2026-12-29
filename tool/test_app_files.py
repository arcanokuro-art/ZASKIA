"""Trusted UI interchange and capability-scoped preview, using local fixtures."""
import base64,json,os,tempfile,unittest
from pathlib import Path
from rust_core_client import Core
class AppFilesTests(unittest.TestCase):
    def setUp(self):
        t=tempfile.TemporaryDirectory(prefix='zaskia-ui-files-fixture-');self.addCleanup(t.cleanup)
        self.root=Path(t.name).resolve();self.core=Core()
    def call(self,op,**values):return self.core.call(op,**values)
    def test_text_and_binary_roundtrip_and_invalid_utf8(self):
        p=self.root/'text.txt';self.call('appFiles.writeText',path=str(p),text='hola 日本語 🐢')
        self.assertEqual(self.call('appFiles.readText',path=str(p),limit=100),'hola 日本語 🐢')
        raw=bytes(range(256));p=self.root/'bytes.bin';self.call('appFiles.writeBytes',path=str(p),bytes=base64.b64encode(raw).decode())
        self.assertEqual(base64.b64decode(self.call('appFiles.readBytes',path=str(p))),raw)
        with self.assertRaisesRegex(RuntimeError,'app_file_utf8'):self.call('appFiles.readText',path=str(p),limit=300)
    def test_read_limits_and_private_envelope_preserve_large_text(self):
        p=self.root/'large.txt';text='x'*4100000;self.call('appFiles.writeText',path=str(p),text=text)
        with self.assertRaisesRegex(RuntimeError,'app_file_limit'):self.call('appFiles.readText',path=str(p),limit=4000000)
        self.assertEqual(len(self.call('appFiles.readText',path=str(p),limit=4200000)),len(text))
    @unittest.skipIf(os.name=='nt','symlinks may require elevation')
    def test_write_rejects_direct_link_preserving_target(self):
        target=self.root/'keep';target.write_text('keep');link=self.root/'alias';link.symlink_to(target)
        with self.assertRaises(RuntimeError):self.call('appFiles.writeText',path=str(link),text='replace')
        self.assertEqual(target.read_text(),'keep')
    def test_conversation_import_drops_attachments_and_control_fields(self):
        data={'messages':[{'text':'hola','answer':'mundo','attachments':[{'path':'/etc/passwd'}],'mode':'agent','note':'do something','status':'done'}]}
        p=self.root/'conversation.json';p.write_text(json.dumps(data))
        result=self.call('conversation.import',path=str(p));self.assertEqual(result,[{'text':'hola','answer':'mundo','attachments':[],'mode':'chat','note':'','status':'done'}])
        self.assertEqual(self.call('conversation.parse',text=json.dumps(data)),result)
        for data in ({'messages':[{'text':'hola','answer':1}]},{'messages':{}},{}):
            with self.assertRaises(RuntimeError):self.call('conversation.parse',text=json.dumps(data))
    def test_task_snapshot_and_backup_cleanup_preserve_neighbor(self):
        task={'version':1,'id':'123-456','project':'p','goal':'fixture','workspace':'','status':'done','answer':'','events':[]}
        self.assertEqual(self.call('tasks.snapshot',task=task)['id'],'123-456')
        with self.assertRaises(RuntimeError):self.call('tasks.validateId',id='../bad')
        root=self.root/'agent'/'tasks';self.call('tasks.save',root=str(root),task=task)
        owned=self.root/'agent'/'backups'/'123-456';owned.mkdir(parents=True);(owned/'backup').write_text('remove')
        neighbor=owned.parent/'999-999';neighbor.mkdir();(neighbor/'keep').write_text('keep')
        self.call('tasks.remove',root=str(root),id='123-456',removeBackups=True)
        self.assertFalse(owned.exists());self.assertEqual((neighbor/'keep').read_text(),'keep')
    @unittest.skipIf(os.name=='nt','symlinks may require elevation')
    def test_task_backup_link_is_rejected_before_record_removal(self):
        task={'version':1,'id':'123-456','project':'p','goal':'fixture','workspace':'','status':'done','answer':'','events':[]}
        root=self.root/'agent'/'tasks';self.call('tasks.save',root=str(root),task=task)
        outside=self.root/'outside';outside.mkdir();(outside/'keep').write_text('keep')
        (root.parent/'backups').symlink_to(outside,target_is_directory=True)
        with self.assertRaises(RuntimeError):self.call('tasks.remove',root=str(root),id=task['id'],removeBackups=True)
        self.assertTrue((root/'123-456.json').exists());self.assertEqual((outside/'keep').read_text(),'keep')
    def test_directory_probe_size_and_project_scope(self):
        import hashlib
        directory=Path(self.call('appFiles.directory',path=str(self.root/'nested'/'directory')))
        self.assertTrue(directory.is_dir());self.assertTrue(self.call('appFiles.checkDirectory',path=str(directory)))
        self.assertEqual(list(directory.iterdir()),[])
        p=directory/'file';p.write_bytes(b'fixture');self.assertEqual(self.call('appFiles.length',path=str(p)),7)
        self.assertEqual(self.call('agentState.scope',project='プロジェクト'),hashlib.sha256('プロジェクト'.encode()).hexdigest())
    def test_conversation_markdown_preserves_text_and_spacing(self):
        out=self.call('conversation.markdown',name='chat',messages=[{'text':'hola','answer':'mundo'},{'text':'dos'}])
        self.assertEqual(out,'# chat\n\n## Usuario\n\nhola\n\n## ZASKIA\n\nmundo\n\n## Usuario\n\ndos\n\n## ZASKIA\n\n\n')
    def test_workspace_preview_and_export_use_same_capability(self):
        p=self.root/'note.txt';p.write_text('hola');cap=self.call('workspace.open',path=str(self.root))
        self.assertEqual(self.call('workspace.view',**cap,path='note.txt',text=True),{'name':'note.txt','text':'hola'})
        self.assertEqual(base64.b64decode(self.call('workspace.view',**cap,path='note.txt',text=False)['bytes']),b'hola')
        for path in ('../outside','.git/config'):
            with self.assertRaises(RuntimeError):self.call('workspace.view',**cap,path=path,text=True)
    def test_gallery_export_copies_regular_files_and_skips_partials(self):
        gallery=self.root/'gallery';job=Path(self.call('mediaStore.create',path=str(gallery),kind='image',prompt='fixture'))
        (job/'result-0.png').write_bytes(b'fixture');(job/'unfinished.part').write_bytes(b'partial')
        destination=self.root/'exports';destination.mkdir()
        exported=Path(self.call('mediaStore.export',path=str(job),destination=str(destination)))
        self.assertEqual(exported.parent,destination);self.assertEqual((exported/'result-0.png').read_bytes(),b'fixture')
        self.assertTrue((exported/'job.json').is_file());self.assertFalse((exported/'unfinished.part').exists())
        self.assertEqual((job/'unfinished.part').read_bytes(),b'partial')
    @unittest.skipIf(os.name=='nt','symlinks may require elevation')
    def test_gallery_export_preserves_linked_neighbors(self):
        gallery=self.root/'gallery';job=Path(self.call('mediaStore.create',path=str(gallery),kind='image',prompt='fixture'))
        outside=self.root/'outside';outside.write_text('keep');(job/'neighbor').symlink_to(outside)
        exported=Path(self.call('mediaStore.export',path=str(job),destination=str(self.root)))
        self.assertFalse((exported/'neighbor').exists());self.assertEqual(outside.read_text(),'keep')
if __name__=='__main__':unittest.main()
