"""Download controller and verified-file publication through the production ABI."""
import hashlib
import json
from pathlib import Path
import tempfile
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading
from rust_core_client import Core

class DownloadQueueTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.core=Core()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-queue-')
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve()
    def state(self, **extra):
        return dict(id='a', destination=str(self.root/'model.gguf'),status='En cola',error='',
                    progress=None,received=0,total=None,bytesPerSecond=0,
                    finished=False,running=False,paused=False,cancelled=False,**extra)
    def transition(self, state, event, **extra):
        return self.core.call('downloadQueue.transition',state=state,event=event,**extra)
    def download(self, name='weights/file space#1.GGUF'):
        return dict(repo='owner/model',revision='a'*40,metadata=dict(rfilename=name,lfs=dict(size=12,sha256='b'*64)),destination=str(self.root/'old.gguf'))
    def test_pick_network_limit_and_collision_policy(self):
        a=self.state(); b=dict(a,id='b'); c=dict(a,id='c',destination=str(self.root/'other'))
        a['running']=True
        rows=[a,b,c]
        self.assertEqual(self.core.call('downloadQueue.plan',action='pick',rows=rows,allowNetwork=True,maxActive=2)['index'],2)
        self.assertIsNone(self.core.call('downloadQueue.plan',action='pick',rows=rows,allowNetwork=True,maxActive=1)['index'])
        self.assertTrue(self.core.call('downloadQueue.plan',action='pick',rows=rows,allowNetwork=False,maxActive=2)['pauseAll'])
        self.assertTrue(self.core.call('downloadQueue.plan',action='duplicate',rows=rows,id='b'))
        self.assertFalse(self.core.call('downloadQueue.plan',action='resume',rows=[a,dict(a,running=False)],index=1))
        with self.assertRaisesRegex(RuntimeError,'download_count_limit'):
            self.core.call('downloadQueue.plan',action='pick',rows=[a]*2001,allowNetwork=True,maxActive=2)
    def test_pause_cancel_and_settle_order(self):
        state=self.transition(self.state(),'begin')['state']
        paused=self.transition(state,'pause');self.assertTrue(paused['stop'])
        cancelled=self.transition(paused['state'],'cancel')['state']
        self.assertFalse(self.transition(cancelled,'pause')['persist'])
        settled=self.transition(cancelled,'settle')
        self.assertEqual(settled['state']['status'],'Cancelada')
        self.assertFalse(settled['state']['paused']);self.assertTrue(settled['delete'])
        resumed=self.transition(settled['state'],'resume')
        self.assertFalse(resumed['state']['finished']);self.assertTrue(resumed['pump'])
        self.assertFalse(self.core.call('downloadQueue.canRemove',state=resumed['state']))
    def test_complete_fail_and_enqueue_generation(self):
        state=self.state();state['received']=20
        done=self.transition(state,'complete')['state']
        self.assertEqual((done['total'],done['progress'],done['status']),(20,1,'Guardado'))
        self.assertTrue(self.core.call('downloadQueue.canRemove',state=done))
        failure=self.transition(state,'failed',error='fallo')['state']
        self.assertEqual(failure['status'],'Error');self.assertTrue(failure['finished'])
        for disposed,initial,current,pause in [(False,1,1,False),(True,1,1,True),(False,1,2,True)]:
            result=self.transition(state,'enqueueReady',disposed=disposed,initialGeneration=initial,generation=current)
            self.assertEqual(result['state']['paused'],pause)
    def test_progress_throttle_clamp_and_clock_rewind(self):
        args=dict(received=40,total=20,now=1000,priorTime=1000,priorBytes=30,bytesPerSecond=5)
        value=self.core.call('downloadQueue.progress',**args)
        self.assertEqual(value['progress'],1);self.assertFalse(value['notify']);self.assertEqual(value['bytesPerSecond'],5)
        args['now']=1500
        value=self.core.call('downloadQueue.progress',**args)
        self.assertEqual(value['bytesPerSecond'],20);self.assertEqual(value['priorBytes'],40)
        args.update(now=900,total=0,received=5)
        value=self.core.call('downloadQueue.progress',**args)
        self.assertIsNone(value['progress']);self.assertFalse(value['notify'])
    def test_prepare_url_metadata_and_existing_target(self):
        download=self.download()
        value=self.core.call('downloadQueue.prepare',download=download,root=str(self.root))
        self.assertEqual(value['destination'],str(self.root/'owner--model'/('a'*40)/'weights/file space#1.GGUF'))
        self.assertIn('/weights/file%20space%231.GGUF',value['url'])
        self.assertEqual(value['expectedSize'],12);self.assertTrue(value['gguf']);self.assertEqual(value['sha'],'b'*64)
        existing=self.core.call('downloadQueue.prepare',download=download)
        self.assertEqual(existing['destination'],download['destination'])
        for invalid in ['../escape','x/../escape','x\\escape']:
            with self.assertRaisesRegex(RuntimeError,'download_filename'):
                self.core.call('downloadQueue.prepare',download=self.download(invalid),root=str(self.root))
    def test_restore_pauses_and_observes_partial_without_deleting_final(self):
        value=self.download('file.gguf');value.update(received=2,total=20,finished=False)
        dest=Path(value['destination']);dest.write_bytes(b'final');Path(str(dest)+'.part').write_bytes(b'123456')
        restored=self.core.call('downloadQueue.restore',items=[value])[0]
        self.assertEqual(restored['received'],6);self.assertEqual(restored['progress'],.3)
        self.assertTrue(restored['paused']);self.assertFalse(restored['running'])
        self.assertTrue(self.core.call('downloadQueue.deletePartial',destination=str(dest)))
        self.assertFalse(self.core.call('downloadQueue.deletePartial',destination=str(dest)))
        self.assertEqual(dest.read_bytes(),b'final')
    def transfer(self):
        body=b'GGUF-synthetic-publication-test'
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*args):pass
            def do_GET(self):
                self.send_response(200);self.send_header('Content-Length',str(len(body)));self.end_headers();self.wfile.write(body)
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        self.addCleanup(lambda:(server.shutdown(),server.server_close(),thread.join(2)))
        destination=self.root/'model.gguf';partial=Path(str(destination)+'.part')
        ident=self.core.call('transfer.start',url=f'http://127.0.0.1:{server.server_port}/',path=str(partial),expectedSize=len(body),sha=hashlib.sha256(body).hexdigest(),gguf=True)['id']
        deadline=time.monotonic()+10
        while time.monotonic()<deadline:
            result=self.core.call('transfer.poll',id=ident)
            if result['done']:break
            time.sleep(.01)
        self.assertTrue(result['done']);self.assertEqual(result['phase'],'completed')
        self.core.call('transfer.release',id=ident)
        return destination,partial,body,result['fileStamp']
    def test_verified_receipt_publishes_exact_file(self):
        destination,partial,body,receipt=self.transfer()
        # A JSON roundtrip is the Dart boundary; large file IDs must be strings.
        receipt=json.loads(json.dumps(receipt))
        for key in ('inode','device','index'):
            if key in receipt:self.assertIsInstance(receipt[key],str)
        result=self.core.call('downloadQueue.publish',destination=str(destination),receipt=receipt)
        self.assertEqual(result['received'],len(body));self.assertFalse(partial.exists());self.assertEqual(destination.read_bytes(),body)
    def test_replaced_partial_never_publishes_unverified_bytes(self):
        destination,partial,body,receipt=self.transfer()
        replacement=self.root/'replacement';replacement.write_bytes(b'x'*len(body));replacement.replace(partial)
        with self.assertRaisesRegex(RuntimeError,'transfer_conflict'):
            self.core.call('downloadQueue.publish',destination=str(destination),receipt=receipt)
        self.assertFalse(destination.exists());self.assertEqual(partial.read_bytes(),b'x'*len(body))

if __name__=='__main__':unittest.main()
