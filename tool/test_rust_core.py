"""Malformed-file and protocol regression fixtures, not real GPU inference.
Real GGUF evidence is generated separately by rust_provider_gguf_smoke.py.
"""
import json
import struct
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from rust_core_client import Core

class CoreTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.core = Core()
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
    def call(self, op, **values): return self.core.call(op, **values)
    def test_agent_verification_obligations_are_independent_and_hash_exact(self):
        state=self.call('agentState.initial')
        untouched=self.call('agentState.initial')
        def observe(tool,path,hash):
            nonlocal state
            state=self.call('agentState.observe',state=state,tool=tool,
                            result=dict(path=path,sha256=hash,verified=True))
        observe('files.write','nota.txt','a'*64)
        self.assertFalse(state['allowFinal'])
        observe('files.read','nota.txt','b'*64)
        self.assertFalse(state['allowFinal'])
        self.assertEqual(state['pendingPaths'],['nota.txt'])
        observe('files.read','otro.txt','a'*64)
        self.assertFalse(state['allowFinal'])
        observe('files.read','nota.txt','a'*64)
        self.assertTrue(state['allowFinal'])
        self.assertTrue(untouched['allowFinal'])
        observe('files.write','nota.txt','c'*64)
        self.assertFalse(state['allowFinal'])
        self.assertNotIn('nota.txt',state['observed'])
        malformed=self.core.envelope(dict(op='agentState.observe',state=dict(pending={'x':1},observed={}),
                                         tool='files.read',result={}))
        self.assertFalse(malformed['ok'])

    def test_agent_budget_exact_charge_and_overflow_are_native(self):
        self.assertEqual(self.call('agentState.budget',limit=100,used=90,tokens=11),
                         dict(used=101,remaining=-1,exhausted=True))
        for used,tokens in [(0,-1),(2**63-1,1),(2**63,0)]:
            self.assertFalse(self.core.envelope(dict(op='agentState.budget',limit=100,used=used,tokens=tokens))['ok'])

        self.assertEqual(self.call('agentState.step',context=1024,maxTokens=512,
                                   remaining=100,limit=4096,used=0),50)
        self.assertFalse(self.core.envelope(dict(op='agentState.step',context=1024,maxTokens=512,
                                                remaining=63,limit=4096,used=0))['ok'])

    def test_transfer_policy_rejects_unsafe_ranges_through_the_production_abi(self):
        base=dict(status=206,offset=4,expectedSize=8,contentLength=4,range='bytes 4-7/8')
        self.assertEqual(self.call('transfer.plan',**base),dict(offset=4,total=8))
        for overrides in [dict(range='bytes 4-8/8'),dict(range='bytes 4-6/8'),
                          dict(range='bytes 0-7/8'),dict(contentLength=3),
                          dict(encoding='gzip'),dict(expectedSize=9),dict(offset=-1)]:
            with self.subTest(overrides=overrides):
                result=self.core.envelope(dict(op='transfer.plan',**(base|overrides)))
                self.assertFalse(result['ok'])
        self.assertEqual(self.call('transfer.validate',sha='AB'*32)['sha'],'ab'*32)
        for sha in ['', 'g'*64, 4]:
            self.assertFalse(self.core.envelope(dict(op='transfer.validate',sha=sha))['ok'])
        # Exact integer comparison beyond floating point precision.
        total=2**53+3
        large=base|dict(range=f'bytes 4-{total-1}/{total}',expectedSize=total,
                        contentLength=total-4)
        self.assertEqual(self.call('transfer.plan',**large)['total'],total)
        large['expectedSize']=total-1
        self.assertFalse(self.core.envelope(dict(op='transfer.plan',**large))['ok'])

    def test_project_header_cache_is_bounded_to_headers_and_invalidated_by_writes(self):
        root=str(self.root/'projects')
        p=self.call('projects.create',root=root,name='Before')
        p['data']={'body':'x'*4100000}
        self.call('projects.save',root=root,project=p)
        cold=self.call('projects.summaries',root=root)
        warm=self.call('projects.summaries',root=root)
        self.assertEqual(cold['recordReads'],1)
        self.assertEqual(warm['recordReads'],0)
        self.assertEqual(warm['metadataCacheHits'],1)
        self.assertEqual(warm['projects'][0]['data'],{})
        self.call('projects.configure',root=root,id=p['id'],name='After',options={'locked':True})
        changed=self.call('projects.summaries',root=root)
        self.assertEqual(changed['recordReads'],1)
        self.assertEqual(changed['projects'][0]['name'],'After')
        # Full reads always verify the current file, even after a warm summary.
        path=Path(root)/p['id']/'project.json'
        record=json.loads(path.read_text(encoding='utf-8'));record['options']['locked']=False
        record['name']='External change';path.write_text(json.dumps(record),encoding='utf-8')
        fresh=self.call('projects.read',root=root,id=p['id'])
        self.assertFalse(fresh['options']['locked'])
        self.assertEqual(len(fresh['data']['body']),4100000)
        self.assertEqual(self.call('projects.summaries',root=root)['projects'][0]['name'],'External change')
        path.write_text('{',encoding='utf-8')
        result=self.call('projects.summaries',root=root)
        self.assertEqual(result['projects'][0]['loadError'],'record_invalid_json')
        self.call('projects.remove',root=root,id=p['id'])
        self.assertEqual(self.call('projects.summaries',root=root)['projects'],[])

    def test_broker_fifo_queued_cancel_does_not_overtake_owner(self):
        scope=self.call('broker.scope')
        def enqueue():return self.call('broker.enqueue',scope=scope)
        def action(op,ticket):return self.call('broker.'+op,scope=scope,ticket=ticket)
        first=enqueue();second=enqueue();third=enqueue()
        self.addCleanup(lambda:action('release',third))
        self.addCleanup(lambda:action('release',second))
        self.addCleanup(lambda:action('release',first))
        self.assertEqual(action('wait',first),'active')
        self.assertEqual(action('wait',second),'queued')
        ready=threading.Event();result=[]
        waiter=threading.Thread(target=lambda:(result.append(action('wait',third)),ready.set()))
        waiter.start()
        action('cancel',second)
        self.assertEqual(action('wait',second),'cancelled')
        self.assertEqual(action('wait',first),'active')
        action('release',first);waiter.join(timeout=2)
        self.assertTrue(ready.is_set());self.assertEqual(result,['active'])
        action('release',first) # stale owner cannot release the new owner
        self.assertEqual(action('wait',third),'active')

    def test_broker_active_cancel_holds_ownership_until_release_and_isolates_scopes(self):
        scope=self.call('broker.scope');other=self.call('broker.scope')
        first=self.call('broker.enqueue',scope=scope);second=self.call('broker.enqueue',scope=scope)
        parallel=self.call('broker.enqueue',scope=other)
        for group,ticket in [(scope,first),(scope,second),(other,parallel)]:
            self.addCleanup(lambda g=group,t=ticket:self.call('broker.release',scope=g,ticket=t))
        self.call('broker.cancel',scope=other,ticket=first)
        self.assertEqual(self.call('broker.wait',scope=scope,ticket=first),'active')
        self.call('broker.cancel',scope=scope,ticket=first)
        self.assertEqual(self.call('broker.wait',scope=scope,ticket=first),'cancelled')
        self.assertEqual(self.call('broker.wait',scope=scope,ticket=second),'queued')
        self.assertEqual(self.call('broker.wait',scope=other,ticket=parallel),'active')
        self.call('broker.release',scope=scope,ticket=first)
        self.assertEqual(self.call('broker.wait',scope=scope,ticket=second),'active')

    def test_projects_native_roundtrip_preserves_options_and_owned_attachment(self):
        root=str(self.root/'projects')
        p=self.call('projects.create',root=root,name='Estudio 日本')
        source=self.root/'source.txt';source.write_text('Referencia original',encoding='utf-8')
        copied=Path(self.call('projects.copyAttachment',root=root,id=p['id'],source=str(source)))
        source.unlink()
        self.call('projects.configure',root=root,id=p['id'],name='Renombrada',options={'pinned':True})
        p.update(name='stale title',updated=5,data={'draft':'Último','references':[str(copied)]})
        self.call('projects.save',root=root,project=p,preserveOptions=True)
        saved=self.call('projects.list',root=root)['projects'][0]
        self.assertEqual(saved['name'],'Renombrada')
        self.assertTrue(saved['options']['pinned'])
        self.assertEqual(saved['data']['draft'],'Último')
        self.assertEqual(copied.read_text(encoding='utf-8'),'Referencia original')
        self.call('projects.remove',root=root,id=p['id'])
        self.assertFalse(copied.exists())
        self.assertEqual(self.call('projects.list',root=root)['projects'],[])

    def test_project_paths_reject_traversal_and_corrupt_record_is_preserved(self):
        root=str(self.root/'projects')
        good=self.call('projects.create',root=root,name='Healthy')
        broken=Path(root)/'project-broken';broken.mkdir();(broken/'project.json').write_text('{')
        result=self.call('projects.list',root=root)
        self.assertEqual(len(result['projects']),1)
        self.assertEqual(result['unreadable'][0]['id'],'project-broken')
        self.assertEqual((broken/'project.json').read_text(),'{')
        for id in ['..','../outside','/tmp','a/b','a\\b','']:
            with self.assertRaises(RuntimeError):self.call('projects.remove',root=root,id=id)
        self.assertTrue((Path(root)/good['id']).is_dir())

    def test_projects_refuse_linked_child_and_linked_json(self):
        root=self.root/'projects';root.mkdir()
        outside=self.root/'outside';outside.mkdir();sentinel=outside/'project.json';sentinel.write_text('precious')
        (root/'linked').symlink_to(outside,target_is_directory=True)
        with self.assertRaises(RuntimeError):self.call('projects.remove',root=str(root),id='linked')
        p=self.call('projects.create',root=str(root),name='safe')
        target=root/p['id']/'project.json';target.unlink();target.symlink_to(sentinel)
        with self.assertRaises(RuntimeError):self.call('projects.save',root=str(root),project=p)
        self.assertEqual(sentinel.read_text(),'precious')

    def test_task_recovery_and_export_do_not_execute_or_change_live_export(self):
        root=str(self.root/'tasks');id=self.call('tasks.newId')
        task={'version':1,'id':id,'project':'p','goal':'Crear archivo','workspace':'/user/selected',
              'status':'running','answer':'','events':[{'type':'approval','approved':True}],'model':'tiny','skill':''}
        self.call('tasks.save',root=root,task=task)
        exported=self.call('tasks.export',root=root)
        self.assertEqual(exported[0]['status'],'interrupted')
        self.assertEqual(json.loads((Path(root)/(id+'.json')).read_text())['status'],'running')
        recovered=self.call('tasks.list',root=root,project='p')
        self.assertEqual(recovered[0]['status'],'interrupted')
        self.assertEqual(recovered[0]['events'],task['events'])
        self.assertEqual(self.call('tasks.list',root=root,project='other'),[])
        self.call('tasks.remove',root=root,id=id)
        self.assertFalse((Path(root)/(id+'.json')).exists())

    def test_tasks_reject_malformed_ids_oversize_and_mismatched_filename(self):
        root=str(self.root/'tasks')
        task={'version':1,'id':'1-2','project':'p','goal':'goal','workspace':'','status':'completed','answer':'','events':[]}
        self.call('tasks.save',root=root,task=task)
        for bad in ['../x','1-2/../3','1-2-3','1-x','-1','1-']:
            with self.assertRaises(RuntimeError):self.call('tasks.save',root=root,task={**task,'id':bad})
        with self.assertRaises(RuntimeError):self.call('tasks.save',root=root,task={**task,'answer':'a'*(2*1024*1024)})
        (Path(root)/'9-9.json').write_text(json.dumps(task))
        (Path(root)/'8-8.json').write_text('{')
        self.assertEqual(len(self.call('tasks.list',root=root,project='p')),1)
        self.assertEqual((Path(root)/'8-8.json').read_text(),'{')

    def test_agent_library_atomic_roundtrip_skill_restrictions_and_mcp(self):
        path=str(self.root/'agent'/'library.json')
        skill={'id':'study','name':'Estudiar','instructions':'Explica 日本','enabled':True}
        lib={'version':1,'skills':[skill],'schedules':[],'memory':{'key':'Valor'},'mcpEndpoint':'http://127.0.0.1:1234/mcp'}
        self.call('agentLibrary.save',path=path,library=lib)
        self.assertEqual(self.call('agentLibrary.read',path=path),lib)
        imported=self.call('agentLibrary.importSkill',text=json.dumps({'format':'ZASKIA-SKILL-1','skill':skill}))
        self.assertFalse(imported['enabled']);self.assertNotEqual(imported['id'],skill['id'])
        for extra in ['command','permissions','hooks']:
            with self.assertRaises(RuntimeError):self.call('agentLibrary.skill',skill={**skill,extra:'execute'})
        for endpoint in ['https://127.0.0.1','http://localhost/mcp','http://169.254.169.254','http://u:p@127.0.0.1','http://127.0.0.1?token=x']:
            with self.assertRaises(RuntimeError):self.call('agentLibrary.save',path=path,library={**lib,'mcpEndpoint':endpoint})
        self.assertEqual(self.call('agentLibrary.read',path=path),lib)
        with self.assertRaises(RuntimeError):self.call('agentLibrary.validate',library={**lib,'skills':[skill,skill]})

    def test_agent_library_malformed_optional_fields_never_erase_saved_data(self):
        path=str(self.root/'library.json')
        good={'version':1,'skills':[],'schedules':[],'memory':{'note':'Keep'},'mcpEndpoint':''}
        self.call('agentLibrary.save',path=path,library=good)
        for key,value in [('schedules',{}),('memory',[]),('mcpEndpoint',42)]:
            with self.assertRaises(RuntimeError):self.call('agentLibrary.save',path=path,library={**good,key:value})
            self.assertEqual(self.call('agentLibrary.read',path=path),good)
        schedule={'id':'s','project':'p','goal':'test','due':2**63,'repeatMinutes':0,'enabled':True}
        with self.assertRaises(RuntimeError):self.call('agentLibrary.schedule',schedule=schedule)

    def test_agent_archive_library_preserves_destination_and_disables_imports(self):
        empty={'version':1,'skills':[],'schedules':[],'memory':{},'mcpEndpoint':''}
        existing={**empty,'memory':{'keep':'destination'},'mcpEndpoint':'http://127.0.0.1:1234/mcp'}
        incoming={**empty,'skills':[{'id':'s','name':'Study','instructions':'Explain','enabled':True}],
          'schedules':[{'id':'1','project':'old','goal':'Study','due':1,'repeatMinutes':15,'enabled':True}],
          'memory':{'keep':'source','new':'remember'}}
        result=self.call('agentArchive.library',existing=existing,incoming=incoming,projects={'old':'project-new'})
        self.assertEqual(result['mcpEndpoint'],existing['mcpEndpoint'])
        self.assertEqual(result['memory'],{'keep':'destination','new':'remember'})
        self.assertFalse(result['skills'][0]['enabled']);self.assertNotEqual(result['skills'][0]['id'],'s')
        self.assertFalse(result['schedules'][0]['enabled']);self.assertEqual(result['schedules'][0]['project'],'project-new')
        repeated=self.call('agentArchive.library',existing=result,incoming=incoming,projects={})
        self.assertEqual(len(repeated['skills']),1)
        with self.assertRaises(RuntimeError):self.call('agentArchive.library',existing=existing,incoming={**incoming,'mcpEndpoint':existing['mcpEndpoint']},projects={})

    def test_agent_archive_history_never_restores_workspace_or_active_status(self):
        task={'version':1,'id':'1-2','project':'old','goal':'write','workspace':'/private/original','status':'approval','answer':'','events':[{'type':'approval','approved':True}]}
        result=self.call('agentArchive.task',task=task,projects={'old':'project-new'})
        self.assertNotEqual(result['id'],task['id']);self.assertEqual(result['workspace'],'')
        self.assertEqual(result['status'],'interrupted');self.assertEqual(result['events'],task['events'])
        complete=self.call('agentArchive.task',task={**task,'status':'completed'},projects={'old':'project-new'})
        self.assertEqual(complete['status'],'completed')
        self.assertIsNone(self.call('agentArchive.task',task=task,projects={}))
        self.assertFalse((self.root/'private').exists())

    def test_library_checkpoint_detects_concurrent_edit_and_rolls_back_only_own_change(self):
        path=str(self.root/'agent'/'library.json')
        original=self.call('agentLibrary.checkpoint',path=path)
        self.assertIsNone(original['library'])
        empty={'version':1,'skills':[],'schedules':[],'memory':{},'mcpEndpoint':''}
        saved=self.call('agentLibrary.compareSave',path=path,stamp=original['stamp'],library=empty)
        edited={**empty,'memory':{'new':'Concurrent edit'}}
        self.call('agentLibrary.save',path=path,library=edited)
        with self.assertRaises(RuntimeError):self.call('agentLibrary.compareSave',path=path,stamp=saved['stamp'],library=None)
        self.assertEqual(self.call('agentLibrary.read',path=path),edited)
        checkpoint=self.call('agentLibrary.checkpoint',path=path)
        self.call('agentLibrary.compareSave',path=path,stamp=checkpoint['stamp'],library=original['library'])
        self.assertFalse(Path(path).exists())

    def test_agent_library_due_foreground_at_most_one_no_catchup_unicode_limits(self):
        schedule={'id':'1','project':'p','goal':'study','due':100,'repeatMinutes':15,'enabled':True}
        lib={'version':1,'skills':[],'schedules':[schedule,{**schedule,'id':'2'}],'memory':{},'mcpEndpoint':''}
        result=self.call('agentLibrary.takeDue',library=lib,project='p',now=1000000)
        self.assertEqual(len(result['due']),1)
        self.assertEqual(result['library']['schedules'][0]['due'],1900000)
        self.assertEqual(result['library']['schedules'][1]['due'],100)
        with self.assertRaises(RuntimeError):self.call('agentLibrary.schedule',schedule={**schedule,'repeatMinutes':1})
        with self.assertRaises(RuntimeError):self.call('agentLibrary.skill',skill={'id':'ok','name':'😀'*41,'instructions':'','enabled':True})

    def test_large_legacy_project_is_visible_lazy_loaded_and_saved_without_expanding_agent_abi(self):
        root=str(self.root/'projects')
        p=self.call('projects.create',root=root,name='Long conversation')
        p['data']={'draft':'x'*4_100_000,'messages':[]}
        file=Path(root)/p['id']/'project.json'
        file.write_text(json.dumps(p),encoding='utf-8')
        original=file.read_bytes()
        summary=self.call('projects.summaries',root=root)['projects'][0]
        self.assertEqual(summary['data'],{});self.assertEqual(summary['name'],p['name'])
        self.assertEqual(self.call('projects.read',root=root,id=p['id'])['data'],p['data'])
        self.assertEqual(file.read_bytes(),original)
        request={'op':'projects.save','root':root,'project':p}
        self.assertEqual(self.core.envelope(request)['error'],'request_limit')
        self.assertTrue(self.core.envelope(request,storage=True)['ok'])
        self.assertEqual(self.core.envelope({'op':'version'},storage=True)['error'],'unsupported_storage_operation')
        self.call('projects.configure',root=root,id=p['id'],name='Renamed',options={'pinned':True})
        self.call('projects.save',root=root,project=p,preserveOptions=True)
        read=self.call('projects.read',root=root,id=p['id'])
        self.assertEqual(read['name'],'Renamed');self.assertTrue(read['options']['pinned'])
        self.assertEqual(read['data'],p['data'])

    def test_unreadable_projects_have_summary_rows_and_original_bytes_are_retained(self):
        root=self.root/'projects';folder=root/'project-broken';folder.mkdir(parents=True)
        file=folder/'project.json';file.write_text('{')
        result=self.call('projects.summaries',root=str(root))
        self.assertEqual(result['projects'][0]['id'],'project-broken')
        self.assertTrue(result['projects'][0]['loadError'])
        self.assertEqual(file.read_text(),'{')
        with self.assertRaises(RuntimeError):self.call('projects.read',root=str(root),id='project-broken')

    def test_catalog_cache_scope_and_probe_stat_without_loading_weight_payload(self):
        path=str(self.root/'catalog.json');file=self.root/'model.gguf';file.write_bytes(b'GGUF')
        probe=self.call('catalog.probe',files=[str(file),str(file.parent/'.'/file.name)],entries={})
        self.assertEqual(len(probe),1)
        row=probe[0];info={'path':str(file),'bytes':4,'mtime':row['mtime'],'format':'GGUF','capabilities':'Text','engine':'CPU','metadata':{}}
        data={'version':1,'scope':'folders','entries':{row['key']:info}}
        self.call('catalog.save',path=path,catalog=data)
        entries=self.call('catalog.read',path=path,scope='folders')['entries']
        self.assertEqual(self.call('catalog.probe',files=[str(file)],entries=entries)[0]['cached'],info)
        self.assertEqual(self.call('catalog.read',path=path,scope='other')['entries'],{})
        with file.open('r+b') as f:f.truncate(5*1024**3)
        self.assertIsNone(self.call('catalog.probe',files=[str(file)],entries=entries)[0]['cached'])
        self.assertEqual(self.call('catalog.probe',files=[str(file)],entries=entries)[0]['sourceBytes'],5*1024**3)

    def test_catalog_groups_package_shards_and_always_rechecks_package_metadata(self):
        (self.root/'config.json').write_text('{}')
        a=self.root/'a.safetensors';b=self.root/'b.safetensors';a.write_bytes(b'1');b.write_bytes(b'2')
        result=self.call('catalog.probe',files=[str(a),str(b)],entries={})
        self.assertEqual(len(result),1);self.assertIsNone(result[0]['cached'])

    def test_download_queue_preserves_invalid_legacy_records_without_restarting_work(self):
        path=self.root/'queue.json'
        good={'repo':'org/model','revision':'a'*40,'metadata':{'rfilename':'weights/模型.gguf'},'destination':'','finished':False,'received':0,'total':None,'status':'Descargando…','error':''}
        bad={**good,'metadata':{'rfilename':'../outside'}}
        path.write_text(json.dumps([bad,good]))
        loaded=self.call('downloads.read',path=str(path))
        self.assertEqual(len(loaded['items']),1);self.assertEqual(len(loaded['unreadable']),1)
        self.assertEqual(loaded['items'][0]['status'],'Pausada')
        self.call('downloads.save',path=str(path),items=loaded['items'])
        self.assertEqual(json.loads(path.read_text(encoding='utf-8'))[-1],bad)
        self.assertEqual(len(self.call('downloads.read',path=str(path))['items']),1)
        original=path.read_bytes()
        for name in ['../outside','/absolute','drive:stream','CON','foo\\bar','part/../file','nul.txt']:
            with self.assertRaises(RuntimeError):self.call('downloads.validate',download={**good,'metadata':{'rfilename':name}})
        with self.assertRaises(RuntimeError):self.call('downloads.save',path=str(path),items=[bad])
        self.assertEqual(path.read_bytes(),original)

    def package(self, config, keys=('linear.weight',), shards=1):
        (self.root/'config.json').write_text(json.dumps(config))
        (self.root/'tokenizer.json').write_text('{}')
        for n in range(shards):
            header=json.dumps({k:{'dtype':'U8','shape':[1],'data_offsets':[0,1]} for k in keys}).encode()
            (self.root/f'model-{n}.safetensors').write_bytes(struct.pack('<Q',len(header))+header+b'\0')
        return self.call('models.inspect',path=str(self.root))
    def test_library_scan_is_canonical_deduplicated_and_ignores_partial(self):
        folder=self.root/'nested';folder.mkdir()
        (folder/'ok.GGUF').write_bytes(b'GGUF')
        (folder/'skip.gguf.part').write_bytes(b'GGUF')
        (folder/'weights.safetensors').write_bytes(b'weights')
        result=self.call('library.scan',roots=[str(self.root),str(folder)],external=False)
        self.assertEqual(result['files'],[str((folder/'ok.GGUF').resolve())])
        self.assertEqual(len(self.call('library.scan',roots=[str(self.root)],external=True)['files']),2)
        self.assertEqual(self.call('library.scan',roots=[str(self.root/'missing')])['files'],[])
    def test_library_scan_never_follows_external_links(self):
        with tempfile.TemporaryDirectory() as outside:
            target=Path(outside)/'outside.gguf';target.write_bytes(b'GGUF')
            (self.root/'link.gguf').symlink_to(target)
            (self.root/'escape').symlink_to(outside,target_is_directory=True)
            self.assertEqual(self.call('library.scan',roots=[str(self.root)])['files'],[])
    def test_document_bm25_prefers_specific_source_with_actual_location(self):
        sources=[{'id':0,'name':'manual','location':'Página 1','text':'manual común general texto '*40},
                 {'id':0,'name':'manual','location':'Página 2','text':'La capital de Francia es París.'}]
        answer=self.call('documents.retrieve',question='capital Francia',sources=sources,budget=1000,limit=4)
        self.assertEqual([(s['id'],s['location']) for s in answer],[(1,'Página 2')])
        self.assertIn('París',answer[0]['text'])
        self.assertEqual(self.call('documents.retrieve',question='pingüinos',sources=sources,budget=1000,limit=4),[])
    def test_documents_support_cjk_and_safe_unicode_budget(self):
        for query,text in [('東京','日本東京の資料'),('北京','中国北京资料'),('서울','한국서울자료'),('énergie','énergie solaire')]:
            source={'id':99,'name':'source','location':'Líneas 1–1','text':text}
            result=self.call('documents.retrieve',question=query,sources=[source],budget=4,limit=1)
            self.assertEqual(result[0]['id'],1)
            self.assertLessEqual(len(result[0]['text'].encode('utf-16-le'))//2,4)
        source={'id':0,'name':'source','location':'Page','text':'capital 😀😀😀'}
        result=self.call('documents.retrieve',question='capital',sources=[source],budget=9,limit=1)[0]['text']
        self.assertLessEqual(len(result.encode('utf-16-le'))//2,9)
    def test_document_chunking_summary_and_limit_guards(self):
        chunks=self.call('documents.chunk',name='manual.txt',text='\n'.join(['alpha']*20+['beta']))
        self.assertEqual([s['location'] for s in chunks],['Líneas 1–20','Líneas 21–21'])
        result=self.call('documents.retrieve',question='resumen',sources=chunks,budget=1,limit=4)
        self.assertEqual(len(result),1)
        self.assertLessEqual(len(result[0]['text']),1)
        with self.assertRaisesRegex(RuntimeError,'document_source_limit'):
            self.call('documents.retrieve',question='alpha',sources=chunks*2049,budget=100,limit=4)
        with self.assertRaisesRegex(RuntimeError,'invalid_document_budget'):
            self.call('documents.retrieve',question='alpha',sources=chunks,budget=64001,limit=4)
    def test_preferences_legacy_roundtrip_and_strict_types(self):
        path=str(self.root/'private'/'settings.json')
        self.assertFalse(self.call('settings.read',path=path)['exists'])
        data=self.call('settings.save',path=path,settings={'language':'ja','threads':1000,'context':-10,'temperature':9,'remember':'yes','replyLanguage':'en','modelFolders':['a','a',3,'b']})
        self.assertEqual((data['threads'],data['context'],data['temperature']),(64,512,2.0))
        self.assertIs(data['remember'],False);self.assertNotIn('replyLanguage',data)
        self.assertEqual(data['modelFolders'],['a','b'])
        loaded=self.call('settings.read',path=path)
        self.assertTrue(loaded['exists']);self.assertEqual(loaded['settings'],data)
        self.assertFalse(list((self.root/'private').glob('.zaskia-record-*')))
    def test_private_record_failure_does_not_overwrite_existing_content(self):
        path=self.root/'settings.json'
        self.call('settings.save',path=str(path),settings={'language':'fr'})
        before=path.read_bytes()
        with self.assertRaises(RuntimeError):self.call('settings.save',path=str(path),settings=[])
        self.assertEqual(path.read_bytes(),before)
        self.call('settings.save',path=str(path),settings={'language':'ko'})
        self.assertEqual(self.call('settings.read',path=str(path))['settings']['language'],'ko')
    def test_assistants_merge_preserves_existing_and_is_repeatable(self):
        old=[{'id':'tutor','name':'Existing','instructions':'Keep','temperature':0.7}]
        incoming=[{'id':'tutor','name':'Import','instructions':'Source','temperature':0.2}]
        merged=self.call('assistants.merge',existing=old,incoming=incoming)
        self.assertEqual(merged[0],old[0]);self.assertNotEqual(merged[1]['id'],'tutor')
        self.assertEqual(self.call('assistants.merge',existing=merged,incoming=incoming),merged)
        path=str(self.root/'assistants.json')
        self.call('assistants.save',path=path,profiles=merged)
        self.assertEqual(self.call('assistants.read',path=path),merged)
        with self.assertRaises(RuntimeError):self.call('assistants.save',path=path,profiles=old+old)
        self.assertEqual(self.call('assistants.read',path=path),merged)
    def test_private_record_rejects_link_and_keeps_external_target(self):
        target=self.root/'external.json';target.write_text('{"language":"en"}')
        link=self.root/'link.json';link.symlink_to(target)
        with self.assertRaisesRegex(RuntimeError,'record_not_regular'):
            self.call('settings.save',path=str(link),settings={'language':'fr'})
        self.assertEqual(target.read_text(),'{"language":"en"}')
    def test_abi_and_unicode_search(self):
        self.assertEqual(self.call('version')['abi'],1)
        for text,query,result in [('MÚSICA 日本語','música',True),('a\0B','\0b',True),('chat','missing',False),('chat','',True)]:
            self.assertEqual(self.call('search.contains',text=text,query=query),result)
        self.assertFalse(self.core.envelope({'op':'not_a_service'})['ok'])
    def test_gguf_header_metadata(self):
        def string(s):
            b=s.encode();return struct.pack('<Q',len(b))+b
        entries=b''.join(string(k)+struct.pack('<I',8)+string(v) for k,v in [('general.architecture','qwen2'),('general.name','Prueba 日本語')])
        p=self.root/'test.gguf';p.write_bytes(b'GGUF'+struct.pack('<IQQ',3,0,2)+entries)
        info=self.call('models.inspect',path=str(p))
        self.assertEqual(info['format'],'GGUF v3')
        self.assertEqual(info['metadata']['Nombre del modelo'],'Prueba 日本語')
        self.assertTrue(info['capabilities'].startswith('Texto'))
    def test_truncated_gguf_and_oversized_metadata(self):
        p=self.root/'bad.gguf'
        for data in [b'GGUF',b'GGUF'+struct.pack('<IQQ',3,0,100001),b'nope']:
            p.write_bytes(data)
            self.assertIn('Lectura',self.call('models.inspect',path=str(p))['metadata'])
    def test_awq_gptq_mlx_packages(self):
        for config,expected in [({'quantization_config':{'quant_method':'awq'}},'AWQ'),({'quantization_config':{'quant_method':'gptq'}},'GPTQ'),({'quantization':{'bits':4,'group_size':64}},'MLX'),({},'SAFETENSORS')]:
            self.assertEqual(self.package(config)['format'],expected)
    def test_exl_from_actual_tensor_names(self):
        self.assertEqual(self.package({},('linear.q_weight','linear.q_scale'))['format'],'EXL2')
        self.assertEqual(self.package({},('linear.trellis','linear.suh','linear.svh'))['format'],'EXL3')
    def test_inconsistent_quantization_is_rejected(self):
        with self.assertRaisesRegex(RuntimeError,'conflicting_quantization'):
            self.package({'quantization_config':{'quant_method':'awq'}},('linear.trellis','linear.su','linear.sv'))
    def test_package_size_counts_all_shards(self):
        result=self.package({},shards=2)
        self.assertEqual(result['bytes'],sum(p.stat().st_size for p in self.root.glob('*.safetensors')))
        self.assertEqual(result['metadata']['Componentes'],'2')
    def test_missing_and_escaping_shards(self):
        self.package({})
        for name in ['missing.safetensors','../other.safetensors','/tmp/evil.safetensors','..\\evil.safetensors','C:evil.safetensors']:
            (self.root/'model.safetensors.index.json').write_text(json.dumps({'weight_map':{'weight':name}}))
            with self.assertRaises(RuntimeError):self.call('models.inspect',path=str(self.root))
    def test_drive_relative_index_is_rejected_before_opening_a_file(self):
        self.package({})
        (self.root/'model.safetensors.index.json').write_text(json.dumps({'weight_map':{'weight':'C:evil.safetensors'}}))
        with self.assertRaisesRegex(RuntimeError,'invalid_shard_path'):self.call('models.inspect',path=str(self.root))
    def test_linked_components_rejected(self):
        self.package({})
        p=self.root/'config.json';p.unlink()
        (self.root/'other.json').write_text('{}');p.symlink_to(self.root/'other.json')
        with self.assertRaisesRegex(RuntimeError,'linked_model_component'):self.call('models.inspect',path=str(self.root))
    def test_tensor_payload_not_read_into_memory(self):
        self.package({})
        p=self.root/'model-0.safetensors'
        with p.open('r+b') as f:f.truncate(5*1024**3)
        self.assertEqual(self.call('models.inspect',path=str(self.root))['bytes'],5*1024**3)
    def test_invalid_offsets_rejected(self):
        self.package({})
        header=json.dumps({'weight':{'data_offsets':[0,99999999]}}).encode()
        (self.root/'model-0.safetensors').write_bytes(struct.pack('<Q',len(header))+header)
        with self.assertRaisesRegex(RuntimeError,'invalid_tensor_offsets'):self.call('models.inspect',path=str(self.root))
    def test_agent_decisions_fail_closed(self):
        for text in ['run shell', '{"type":"final","answer":"..."}', '{"type":"tool","tool":"files.write","arguments":{},"reason":"x","command":"sh"}']:
            with self.assertRaises(RuntimeError):self.call('agent.decision',text=text)
        self.assertEqual(self.call('agent.decision',text='{"type":"final","answer":"Listo 日本語"}')['type'],'final')
    def test_tool_arguments_validate_before_any_operation(self):
        schema={'type':'object','properties':{'path':{'type':'string','maxLength':4}},'required':['path'],'additionalProperties':False}
        for value in [{},{'path':5},{'path':'too long'},{'path':'ok','command':'sh'}]:
            with self.assertRaises(RuntimeError):self.call('tools.validate',value=value,schema=schema)
        self.assertTrue(self.call('tools.validate',value={'path':'ok'},schema=schema))
        self.assertFalse(any(self.root.iterdir()))
    def test_integer_bounds_do_not_round_at_the_float_precision_limit(self):
        with self.assertRaisesRegex(RuntimeError,'schema-range'):
            self.call('tools.validate',value=9007199254740993,schema={'type':'integer','maximum':9007199254740992})
        self.assertTrue(self.call('tools.validate',value=9007199254740992,schema={'type':'integer','maximum':9007199254740992}))
    def test_context_and_memory(self):
        result=self.call('context.build',system='español',turns=[{'user':'x'*5000,'assistant':'a'},{'user':'nuevo'}],context=512,maxTokens=128,maxTurns=20)
        self.assertEqual(result['omittedTurns'],1)
        self.assertEqual(result['messages'][-1]['content'],'nuevo')
        self.assertEqual(self.call('models.estimate',bytes=100,context=1024),125+256*1024*1024)
    def test_local_permission_and_ssrf(self):
        for address in ['http://example.com:80','http://127.0.0.1.evil:80','http://192.168.1.1:80','http://user@127.0.0.1:80','http://127.0.0.1:80/v1?x=1']:
            with self.assertRaises(RuntimeError):self.call('providers.models',provider='vllm',address=address,allowLocalHttp=True)
        with self.assertRaisesRegex(RuntimeError,'local_http_permission_required'):
            self.call('providers.models',provider='vllm',address='http://127.0.0.1:9')

class ProviderProtocolTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def server(self, mode='normal', expected_key=None):
        seen=[];connected=threading.Event()
        class Handler(BaseHTTPRequestHandler):
            protocol_version='HTTP/1.1'
            def log_message(self,*args):pass
            def do_GET(self):
                seen.append(self.path)
                if expected_key is not None and self.headers.get('Authorization') != 'Bearer '+expected_key:
                    self.send_response(401);self.send_header('Content-Length','0');self.end_headers();return
                if mode=='redirect':
                    self.send_response(302);self.send_header('Location','http://example.com/');self.send_header('Content-Length','0');self.end_headers();return
                body=json.dumps({'data':[{'id':'local-fixture'}]}).encode()
                self.send_response(200);self.send_header('Content-Length',str(len(body)));self.end_headers();self.wfile.write(body)
            def do_POST(self):
                seen.append(json.loads(self.rfile.read(int(self.headers['Content-Length']))));connected.set()
                self.send_response(200);self.send_header('Transfer-Encoding','chunked');self.end_headers()
                if mode=='wait':
                    time.sleep(1);return
                events=[{'choices':[{'index':0,'delta':{'content':'Hola 日本語'}}]},{'choices':[{'index':0,'delta':{},'finish_reason':'stop'}],'usage':{'completion_tokens':4}}]
                data=''.join('data: '+json.dumps(e,ensure_ascii=False)+'\n\n' for e in events)
                if mode=='truncated':data='data: {"choices":[]}'
                else:data+='data: [DONE]\n\n'
                # Fragment within UTF-8 and across SSE/HTTP chunk boundaries.
                for b in data.encode():self.wfile.write(b'1\r\n'+bytes([b])+b'\r\n')
                self.wfile.write(b'0\r\n\r\n');self.wfile.flush()
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler);server.daemon_threads=True
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        self.addCleanup(server.server_close);self.addCleanup(server.shutdown)
        return dict(provider='vllm',address=f'http://127.0.0.1:{server.server_port}/v1',allowLocalHttp=True),seen,connected
    def start(self, profile, **values):
        return self.core.call('providers.start',**profile,model='local-fixture',messages=[{'role':'user','content':'hola'}],maxTokens=32,temperature=0.2,**values)['session']
    def drain(self,session):
        result=[];deadline=time.monotonic()+8
        while time.monotonic()<deadline:
            data=self.core.call('providers.poll',session=session);result.extend(data['packets'])
            if data['finished']:return result
            time.sleep(.01)
        self.fail('worker did not terminate')
    def test_stream_and_model_id(self):
        profile,seen,_=self.server()
        self.assertEqual(self.core.call('providers.models',**profile),['local-fixture'])
        packets=self.drain(self.start(profile))
        self.assertEqual(''.join(p.get('message',{}).get('content','') for p in packets),'Hola 日本語')
        self.assertEqual(packets[-1]['eval_count'],4);self.assertTrue(packets[-1]['done'])
        self.assertEqual(seen[-1]['model'],'local-fixture')
    def test_schema_property_order_reaches_the_backend_unchanged(self):
        profile,seen,_=self.server()
        schema={'type':'object','properties':{'type':{'type':'string'},'tool':{'type':'string'},'arguments':{'type':'object'},'reason':{'type':'string'}}}
        packets=self.drain(self.start(profile,schema=schema))
        self.assertTrue(packets[-1]['done'])
        forwarded=seen[-1]['response_format']['json_schema']['schema']['properties']
        self.assertEqual(list(forwarded),['type','tool','arguments','reason'])
    def test_truncated_stream_never_succeeds(self):
        profile,_,_=self.server('truncated')
        packets=self.drain(self.start(profile))
        self.assertFalse(any(p.get('done') for p in packets));self.assertIn('error',packets[-1])
    def test_cancel_closes_socket_and_releases_slot(self):
        profile,_,connected=self.server('wait');session=self.start(profile)
        self.assertTrue(connected.wait(3))
        with self.assertRaisesRegex(RuntimeError,'provider_busy'):self.start(profile)
        before=time.monotonic();self.core.call('providers.cancel',session=session)
        packets=self.drain(session)
        self.assertLess(time.monotonic()-before,2)
        self.assertFalse(any(p.get('done') for p in packets))
        self.assertIn('error',packets[-1])
    def test_redirect_is_never_followed(self):
        profile,seen,_=self.server('redirect')
        with self.assertRaisesRegex(RuntimeError,'provider_http_error'):self.core.call('providers.models',**profile)
        self.assertEqual(seen,['/v1/models'])
    def test_key_survives_client_recreation_without_being_returned(self):
        profile,_,_=self.server(expected_key='memory-only-secret')
        self.assertEqual(self.core.call('providers.models',**profile,apiKey='memory-only-secret'),['local-fixture'])
        self.assertEqual(self.core.call('providers.models',**profile),['local-fixture'])
        with self.assertRaisesRegex(RuntimeError,'provider_http_error'):self.core.call('providers.models',**profile,apiKey='incorrect-key')
        self.assertEqual(self.core.call('providers.models',**profile),['local-fixture'])
        self.assertNotIn('secret',json.dumps(self.core.call('providers.diagnostics')))
    def test_header_injection_is_rejected(self):
        profile,seen,_=self.server();profile['apiKey']='key\r\nX-Evil: true'
        with self.assertRaisesRegex(RuntimeError,'invalid_api_key'):self.core.call('providers.models',**profile)
        self.assertEqual(seen,[])

if __name__=='__main__':unittest.main(verbosity=2)
