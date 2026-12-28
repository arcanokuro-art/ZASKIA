"""Portable backup codec/limits through the production C ABI, not a substitute encoder."""
import base64
import gzip
import json
import os
from pathlib import Path
import tempfile
import unittest
from rust_core_client import Core

LIMIT=64*1024*1024
class BackupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='zaskia-backup-');self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve();self.stage=self.root/'stage';self.stage.mkdir()
    def payload(self,**fields):return {'format':'ZASKIA-1','projects':[],'settings':{},'files':{},**fields}
    def archive(self,payload):
        path=self.root/'archive.zaskia';path.write_bytes(gzip.compress(json.dumps(payload,ensure_ascii=False).encode()));return path
    def unpack(self,path):return self.core.call('backups.unpack',path=str(path),directory=str(self.stage))
    def test_export_roundtrips_all_attachment_locations_and_retains_archive_compatibility(self):
        file=self.root/'document.txt';file.write_text('Hola 日本語 😀',encoding='utf-8')
        item={'name':'document.txt','path':str(file),'image':False}
        data={'attachments':[item],'references':[item],'messages':[{'attachments':[item]}],
              'branches':[{'messages':[{'attachments':[item]}]}]}
        payload=self.payload(format='ZASKIA-3',agent={},assistants=[],projects=[{'id':'original','name':'Proyecto','data':data}])
        target=self.root/'target.zaskia';neighbor=self.root/'target.zaskia.tmp';neighbor.write_text('keep')
        result=self.core.call('backups.export',path=str(target),payload=payload)
        decoded=json.loads(gzip.decompress(target.read_bytes()));self.assertEqual(len(decoded['files']),1)
        self.assertEqual(base64.b64decode(decoded['files'][str(file)]),file.read_bytes())
        self.assertEqual(result['attachments'],len(file.read_bytes()));self.assertEqual(neighbor.read_text(),'keep')
        file.unlink();restored=self.unpack(target);owned=Path(restored['files'][str(file)])
        self.assertTrue(owned.parent.samefile(self.stage));self.assertEqual(owned.read_text(encoding='utf-8'),'Hola 日本語 😀')
        self.assertFalse(file.exists());self.assertEqual(restored['projects'][0]['data'],data)
    def test_untrusted_archive_paths_are_keys_and_never_extraction_destinations(self):
        outside=self.root/'must-not-change';outside.write_text('keep')
        keys=['../../escape',str(outside),'C:\\Windows\\system.ini','/etc/passwd']
        result=self.unpack(self.archive(self.payload(files={key:base64.b64encode(b'safe').decode() for key in keys},projects=[{'name':'P','data':{'references':[{'path':key} for key in keys]}}])))
        self.assertEqual(set(result['files']),set(keys));self.assertEqual(outside.read_text(),'keep')
        for path in result['files'].values():
            owned=Path(path);self.assertTrue(owned.parent.samefile(self.stage));self.assertEqual(owned.read_bytes(),b'safe')
    def test_bad_attachment_cleans_only_files_created_by_this_unpack(self):
        neighbor=self.stage/'keep';neighbor.write_text('keep')
        path=self.archive(self.payload(files={'first':base64.b64encode(b'one').decode(),'bad':'%%%'},projects=[{'name':'P','data':{'references':[{'path':'first'},{'path':'bad'}]}}]))
        with self.assertRaisesRegex(RuntimeError,'backup-base64'):self.unpack(path)
        self.assertEqual(list(self.stage.iterdir()),[neighbor]);self.assertEqual(neighbor.read_text(),'keep')
    def test_corrupt_crc_truncated_json_and_unknown_format_do_not_extract(self):
        path=self.archive(self.payload());corrupt=bytearray(path.read_bytes());corrupt[-8]^=1;path.write_bytes(corrupt)
        with self.assertRaisesRegex(RuntimeError,'backup-gzip'):self.unpack(path)
        for data,error in [(gzip.compress(b'{broken'),'backup-json'),(gzip.compress(b'{"format":"other"}'),'backup-format'),(gzip.compress(b'[]'),'backup-format')]:
            path.write_bytes(data)
            with self.assertRaisesRegex(RuntimeError,error):self.unpack(path)
        self.assertEqual(list(self.stage.iterdir()),[])
    def test_decompression_and_attachment_budgets_are_enforced_before_persistent_changes(self):
        path=self.root/'bomb.zaskia';path.write_bytes(gzip.compress(b'x'*(LIMIT+1)))
        with self.assertRaisesRegex(RuntimeError,'backup-size-limit'):self.unpack(path)
        self.assertEqual(list(self.stage.iterdir()),[])
        attachment=self.root/'large';
        with attachment.open('wb') as file:file.truncate(LIMIT//2+1)
        target=self.root/'existing.zaskia';target.write_bytes(b'keep')
        payload=self.payload(projects=[{'name':'P','data':{'references':[{'path':str(attachment)}]}}])
        with self.assertRaisesRegex(RuntimeError,'backup-attachment-limit'):self.core.call('backups.export',path=str(target),payload=payload)
        self.assertEqual(target.read_bytes(),b'keep');self.assertEqual(list(self.root.glob('.zaskia-backup-*')),[])
    def test_private_storage_can_export_large_conversations_without_widening_agent_abi(self):
        payload=self.payload(projects=[{'name':'Large','data':{'draft':'x'*4_000_001}}])
        target=self.root/'large.zaskia';request={'op':'backups.export','path':str(target),'payload':payload}
        self.assertEqual(self.core.envelope(request)['error'],'request_limit');self.assertFalse(target.exists())
        self.assertTrue(self.core.envelope(request,storage=True)['ok'])
        self.assertEqual(len(json.loads(gzip.decompress(target.read_bytes()))['projects'][0]['data']['draft']),4_000_001)
        denied=self.core.envelope({'op':'tools.validate','value':{},'schema':{}},storage=True)
        self.assertEqual(denied['error'],'unsupported_storage_operation')
    def test_linked_archives_targets_and_staging_directories_are_rejected(self):
        source=self.archive(self.payload());linked=self.root/'link.zaskia'
        try:linked.symlink_to(source)
        except OSError:self.skipTest('Host does not permit links')
        with self.assertRaisesRegex(RuntimeError,'backup-'):self.unpack(linked)
        before=source.read_bytes()
        with self.assertRaisesRegex(RuntimeError,'backup-'):self.core.call('backups.export',path=str(linked),payload=self.payload())
        self.assertEqual(source.read_bytes(),before)
        stage_link=self.root/'stage-link';stage_link.symlink_to(self.stage,target_is_directory=True)
        with self.assertRaisesRegex(RuntimeError,'backup-directory'):self.core.call('backups.unpack',path=str(source),directory=str(stage_link))
    def test_project_restore_remaps_owned_files_and_rolls_back_its_own_failed_create(self):
        stage=self.stage/'source';stage.write_bytes(b'owned data')
        root=self.root/'projects';self.core.call('projects.create',root=str(root),name='Keep')
        item={'name':'file','path':'old','image':False,'selected':True}
        entry={'name':'Restored','data':{'references':[item],'messages':[{'attachments':[item]}]},
               'options':{'pinned':True,'folder':'Study','permission':'never','locked':'bad'}}
        result=self.core.call('backups.project',root=str(root),entry=entry,files={'old':str(stage)})
        record=self.core.call('projects.read',root=str(root),id=result['id'])
        path=Path(record['data']['references'][0]['path'])
        self.assertEqual(path.read_bytes(),b'owned data');self.assertFalse(path.samefile(stage))
        self.assertEqual(record['data']['messages'][0]['attachments'][0]['path'],str(path))
        self.assertEqual(record['options'],{'pinned':True,'folder':'Study'});self.assertEqual(result['data'],{})
        before={p['id'] for p in self.core.call('projects.list',root=str(root))['projects']}
        bad={'name':'Bad','data':{'attachments':[{'path':'old','name':'missing image flag'}]}}
        with self.assertRaisesRegex(RuntimeError,'backup-attachment-invalid'):
            self.core.call('backups.project',root=str(root),entry=bad,files={'old':str(stage)})
        self.assertEqual({p['id'] for p in self.core.call('projects.list',root=str(root))['projects']},before)
    def test_serialized_size_limit_preserves_an_existing_complete_archive(self):
        attachment=self.root/'attachment';
        with attachment.open('wb') as file:file.truncate(LIMIT//2)
        target=self.root/'keep.zaskia';target.write_bytes(b'keep')
        payload=self.payload(projects=[{'name':'Large','data':{'draft':'x'*(22*1024*1024),'references':[{'path':str(attachment)}]}}])
        with self.assertRaisesRegex(RuntimeError,'backup-size-limit'):
            self.core.call('backups.export',path=str(target),payload=payload)
        self.assertEqual(target.read_bytes(),b'keep');self.assertEqual(list(self.root.glob('.zaskia-backup-*')),[])
    def test_unused_entries_do_not_create_files_and_entry_counts_are_bounded(self):
        result=self.unpack(self.archive(self.payload(files={'unused':base64.b64encode(b'ignored').decode()})))
        self.assertEqual(result['files'],{});self.assertEqual(list(self.stage.iterdir()),[])
        payload=self.payload(files={str(i):'' for i in range(20001)})
        with self.assertRaisesRegex(RuntimeError,'backup-file-count'):self.unpack(self.archive(payload))
        self.assertEqual(list(self.stage.iterdir()),[])
    def test_gzip_members_can_split_a_single_json_document_without_ignoring_trailing_data(self):
        body=json.dumps(self.payload()).encode();path=self.root/'members.zaskia'
        path.write_bytes(gzip.compress(body[:10])+gzip.compress(body[10:]));self.assertEqual(self.unpack(path)['format'],'ZASKIA-1')
        path.write_bytes(gzip.compress(body)+gzip.compress(b'{"extra":true}'))
        with self.assertRaisesRegex(RuntimeError,'backup-json'):self.unpack(path)

if __name__=='__main__':unittest.main(verbosity=2)
