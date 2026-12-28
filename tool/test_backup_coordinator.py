"""Whole backup transactions through the same native service used by Flutter."""
import base64
import gzip
import json
from pathlib import Path
import tempfile
import unittest
from rust_core_client import Core

class BackupCoordinatorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-backup-service-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve();self.projects=self.root/'projects';self.profiles=self.root/'profiles.json';self.agent=self.root/'agent'
        self.settings=self.core.call('settings.defaults')
    def archive(self,payload):
        target=self.root/'archive.zaskia';target.write_bytes(gzip.compress(json.dumps(payload).encode()));return target
    def payload(self,**extra):return dict(format='ZASKIA-2',projects=[],assistants=[],settings={},files={},**extra)
    def restore(self,file,**extra):
        args=dict(path=str(file),projectsRoot=str(self.projects),temporaryRoot=str(self.root),currentSettings=self.settings)
        args.update(extra);return self.core.call('backupService.restore',**args)
    def list(self):return self.core.call('projects.list',root=str(self.projects))['projects']
    def test_native_export_and_restore_remap_attachments_and_preserve_neighbors(self):
        project=self.core.call('projects.create',root=str(self.projects),name='Original')
        attachment=self.root/'attachment.txt';attachment.write_bytes(b'owned original')
        project['data']={'references':[dict(name='a.txt',path=str(attachment),image=False)]}
        self.core.call('projects.save',root=str(self.projects),project=project)
        archive=self.root/'native.zaskia';neighbor=self.root/'native.zaskia.tmp';neighbor.write_bytes(b'keep')
        self.core.call('backupService.export',path=str(archive),projectsRoot=str(self.projects),assistantsPath=str(self.profiles),agentRoot=str(self.agent),currentSettings=self.settings)
        data=json.loads(gzip.decompress(archive.read_bytes()));self.assertEqual(data['format'],'ZASKIA-3');self.assertEqual(data['agent']['library']['mcpEndpoint'],'')
        attachment.unlink();self.core.call('projects.remove',root=str(self.projects),id=project['id'])
        result=self.restore(archive);self.assertEqual(result['created'],1)
        restored=self.list()[0];self.assertNotEqual(restored['id'],project['id'])
        path=Path(restored['data']['references'][0]['path']);self.assertEqual(path.read_bytes(),b'owned original')
        self.assertNotEqual(path,attachment);self.assertEqual(neighbor.read_bytes(),b'keep')
        self.assertFalse(list(self.root.glob('zaskia-restore-*')))
    def test_optional_settings_do_not_import_device_paths_and_publish_only_on_success(self):
        baseline=dict(self.settings,modelFolder='/keep',modelFolders=['/keep'],backupFolder='/schedule',backupHours=24,lastProject='local',lastBackup=123,theme='light')
        settings_path=self.root/'settings.json';self.core.call('settings.save',path=str(settings_path),settings=baseline)
        self.settings=baseline
        payload=self.payload();payload['settings']=dict(baseline,theme='dark',modelFolder='/foreign',backupFolder='/foreign',lastProject='foreign')
        archive=self.archive(payload)
        self.assertIsNone(self.restore(archive)['settings']);self.assertEqual(json.loads(settings_path.read_text())['theme'],'light')
        result=self.restore(archive,settings=True,settingsPath=str(settings_path))
        self.assertEqual(result['settings']['theme'],'dark')
        for key in ['modelFolder','modelFolders','backupFolder','backupHours','lastProject','lastBackup']:self.assertEqual(result['settings'][key],baseline[key])
        self.assertEqual(json.loads(settings_path.read_text())['theme'],'dark')
    def test_late_failure_rolls_back_settings_agent_and_only_created_projects(self):
        keep=self.core.call('projects.create',root=str(self.projects),name='Keep')
        settings_path=self.root/'settings.json';self.core.call('settings.save',path=str(settings_path),settings=self.settings)
        library=dict(version=1,skills=[],schedules=[],memory={'keep':'yes'},mcpEndpoint='')
        self.core.call('agentLibrary.save',path=str(self.agent/'library.json'),library=library)
        task=dict(version=1,id='1-1',project='old',goal='goal',workspace='/foreign',status='running',answer='',events=[],model='',skill='')
        payload=self.payload();payload.update(format='ZASKIA-3',projects=[dict(id='old',name='New',data={})],
            agent=dict(format='ZASKIA-AGENT-1',library=dict(library,memory={'new':'yes'}),tasks=[task]),
            assistants=[dict(id='new',name='New',instructions='text',temperature=.7)],settings=dict(self.settings,theme='dark'))
        archive=self.archive(payload);blocked=self.root/'blocked';blocked.write_text('keep')
        with self.assertRaises(RuntimeError):self.restore(archive,settings=True,settingsPath=str(settings_path),agent=True,agentRoot=str(self.agent),assistants=True,assistantsPath=str(blocked/'profiles.json'))
        self.assertEqual([p['id'] for p in self.list()],[keep['id']]);self.assertEqual(json.loads(settings_path.read_text())['theme'],self.settings['theme'])
        self.assertEqual(self.core.call('agentLibrary.read',path=str(self.agent/'library.json')),library)
        self.assertEqual(list((self.agent/'tasks').iterdir()),[]);self.assertEqual(blocked.read_text(),'keep')
        self.assertFalse(list(self.root.glob('zaskia-restore-*')))
        self.assertEqual(self.restore(archive)['created'],1)
    def test_invalid_optional_profiles_or_mcp_and_duplicate_ids_fail_before_changes(self):
        payload=self.payload();payload.update(projects=[dict(name='New',data={})],assistants=[dict(id='bad',name='',instructions='')])
        with self.assertRaises(RuntimeError):self.restore(self.archive(payload))
        self.assertFalse(self.projects.exists())
        payload=self.payload();payload.update(format='ZASKIA-3',agent=dict(format='ZASKIA-AGENT-1',library=dict(version=1,skills=[],schedules=[],memory={},mcpEndpoint='http://127.0.0.1:1234/mcp'),tasks=[]))
        with self.assertRaisesRegex(RuntimeError,'archive_mcp_forbidden'):self.restore(self.archive(payload))
        payload['agent']['library']['mcpEndpoint']='';payload['projects']=[dict(id='same',name='A',data={}),dict(id='same',name='B',data={})]
        with self.assertRaisesRegex(RuntimeError,'backup-project-id'):self.restore(self.archive(payload))
        self.assertFalse(self.projects.exists());self.assertFalse(list(self.root.glob('zaskia-restore-*')))
    def test_unreadable_project_never_replaces_previous_archive(self):
        self.core.call('projects.create',root=str(self.projects),name='Keep')
        broken=self.projects/'project-broken';broken.mkdir();(broken/'project.json').write_text('{bad')
        archive=self.root/'existing.zaskia';archive.write_bytes(b'keep')
        with self.assertRaisesRegex(RuntimeError,'backup-unreadable-projects'):
            self.core.call('backupService.export',path=str(archive),projectsRoot=str(self.projects),assistantsPath=str(self.profiles),agentRoot=str(self.agent),currentSettings=self.settings)
        self.assertEqual(archive.read_bytes(),b'keep');self.assertEqual((broken/'project.json').read_text(),'{bad')
    def test_schedule_uses_native_settings_and_elapsed_time_without_changing_files(self):
        settings=dict(self.settings,backupHours=1,backupFolder=str(self.root),lastBackup=1000)
        def plan(now,working=False):return self.core.call('backupService.schedule',settings=settings,now=now,working=working)
        self.assertFalse(plan(1000+3599999)['due']);self.assertTrue(plan(1000+3600000)['due'])
        self.assertFalse(plan(1000+3600000,True)['due']);self.assertFalse(plan(999)['due'])
        self.assertEqual(Path(plan(3601000)['path']).name,'ZASKIA-3601000.zaskia')
        self.assertEqual(list(self.root.iterdir()),[])

if __name__=='__main__':unittest.main()
