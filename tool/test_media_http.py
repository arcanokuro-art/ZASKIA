"""Real HTTP fixtures for engine JSON; no generative engine is invoked."""
import threading,time,unittest,tempfile
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from rust_core_client import Core
class MediaHttpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        self.ids=[];self.release=threading.Event()
        self.temp=tempfile.TemporaryDirectory(prefix='zaskia-media-http-');self.root=Path(self.temp.name).resolve()
        self.addCleanup(self.temp.cleanup);self.addCleanup(self.clean)
    def clean(self):
        self.release.set()
        for ident in self.ids:
            try:self.core.call('mediaHttp.cancel',id=ident);self.wait(ident);self.core.call('mediaHttp.release',id=ident)
            except RuntimeError:pass
    def server(self,action):
        class Handler(BaseHTTPRequestHandler):
            def log_message(self,*args):pass
            def do_GET(self):
                try:action(self)
                except (ConnectionError,BrokenPipeError):pass
            do_POST=do_GET
        server=ThreadingHTTPServer(('127.0.0.1',0),Handler);server.daemon_threads=True
        thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
        self.addCleanup(lambda:(self.release.set(),server.shutdown(),server.server_close(),thread.join(2)))
        return f'http://127.0.0.1:{server.server_port}/'
    def start(self,url,**extra):
        value=self.core.call('mediaHttp.start',url=url,method='GET',allowed=True,**extra);self.ids.append(value['id']);return value['id']
    def wait(self,ident):
        deadline=time.monotonic()+5
        while time.monotonic()<deadline:
            value=self.core.call('mediaHttp.poll',id=ident)
            if value['done']:return value
            time.sleep(.01)
        self.fail('owned request did not finish')
    def test_download_cleanup_removes_only_the_saved_file_version(self):
        def action(r):r.send_response(200);r.end_headers();r.wfile.write(b'fixture')
        url=self.server(action)
        target=self.root/'result.png'
        state=self.wait(self.start(url,target=str(target)));self.assertIsNone(state['error'])
        descriptor=state['result'];self.assertEqual(self.core.call('mediaHttp.cleanup',outputs=[descriptor])['removed'],1)
        self.assertFalse(target.exists())
        state=self.wait(self.start(url,target=str(target)));self.assertIsNone(state['error']);descriptor=state['result']
        target.rename(self.root/'saved-original');target.write_bytes(b'keep this new file')
        self.assertEqual(self.core.call('mediaHttp.cleanup',outputs=[descriptor])['preserved'],1)
        self.assertEqual(target.read_bytes(),b'keep this new file')
    def test_download_cleanup_preserves_same_size_modified_content(self):
        def action(r):r.send_response(200);r.end_headers();r.wfile.write(b'fixture')
        target=self.root/'same-size.bin';state=self.wait(self.start(self.server(action),target=str(target)));self.assertIsNone(state['error'])
        target.write_bytes(b'changed')
        self.assertEqual(self.core.call('mediaHttp.cleanup',outputs=[state['result']])['preserved'],1)
        self.assertEqual(target.read_bytes(),b'changed')
    def test_json_array_and_unicode(self):
        def action(r):r.send_response(200);r.end_headers();r.wfile.write('["hola","日本語"]'.encode())
        value=self.wait(self.start(self.server(action)))
        self.assertIsNone(value['error']);self.assertEqual(value['result'],['hola','日本語'])
    def test_header_cancellation_releases_without_waiting_for_server(self):
        entered=threading.Event()
        def action(r):entered.set();self.release.wait(3);r.send_response(200);r.end_headers()
        ident=self.start(self.server(action));self.assertTrue(entered.wait(2))
        self.core.call('mediaHttp.cancel',id=ident)
        self.assertEqual(self.wait(ident)['error'],'media_cancelled')
    def test_network_denied_and_credentials_rejected(self):
        with self.assertRaisesRegex(RuntimeError,'network_disabled'):self.core.call('mediaHttp.start',allowed=False,url='http://127.0.0.1:1',method='GET')
        for address in ['file:///tmp','http://user:secret@localhost','http://localhost/path?query=1']:
            with self.assertRaisesRegex(RuntimeError,'media_address'):self.core.call('mediaHttp.validate',address=address)
    def test_http_errors_and_invalid_json_are_failures(self):
        for status,body,error in [(503,b'{}','media_http_503'),(200,b'{broken','media_json')]:
            def action(r,status=status,body=body):r.send_response(status);r.end_headers();r.wfile.write(body)
            self.assertEqual(self.wait(self.start(self.server(action)))['error'],error)
    def test_binary_download_streams_to_owned_temp_and_preserves_neighbor(self):
        target=self.root/'result.bin';neighbor=self.root/'result.bin.part';neighbor.write_bytes(b'keep')
        data=bytes(range(256))*1024
        def action(r):
            r.send_response(200);r.send_header('Content-Length',str(len(data)));r.end_headers();r.wfile.write(data)
        result=self.wait(self.start(self.server(action),target=str(target)))
        self.assertIsNone(result['error']);self.assertEqual(result['result']['bytes'],len(data));self.assertEqual(target.read_bytes(),data)
        self.assertEqual(neighbor.read_bytes(),b'keep');self.assertFalse(list(self.root.glob('.zaskia-media-*')))
    def test_json_instead_of_binary_and_truncation_preserve_previous_file(self):
        target=self.root/'result.bin';target.write_bytes(b'previous')
        def json_response(r):
            r.send_response(200);r.send_header('Content-Type','application/json');r.end_headers();r.wfile.write(b'{"error":"fixture"}')
        value=self.wait(self.start(self.server(json_response),target=str(target),rejectJson=True))
        self.assertEqual(value['error'],'media_not_binary');self.assertEqual(target.read_bytes(),b'previous')
        def truncated(r):
            r.send_response(200);r.send_header('Content-Length','100');r.end_headers();r.wfile.write(b'short')
        value=self.wait(self.start(self.server(truncated),target=str(target)))
        self.assertIsNotNone(value['error']);self.assertEqual(target.read_bytes(),b'previous');self.assertFalse(list(self.root.glob('.zaskia-media-*')))
    def test_multipart_streams_file_and_fields_without_binary_in_abi(self):
        source=self.root/'input.wav';data=bytes(range(256))*1024;source.write_bytes(data)
        captured={}
        def action(r):
            captured['type']=r.headers.get('Content-Type');captured['data']=r.rfile.read(int(r.headers['Content-Length']))
            r.send_response(200);r.end_headers();r.wfile.write(b'{"text":"fixture"}')
        started=self.core.call('mediaHttp.start',url=self.server(action),method='POST',allowed=True,
            upload={'path':str(source),'key':'file','fields':{'model':'whisper','response_format':'json'}})
        self.ids.append(started['id']);result=self.wait(started['id'])
        self.assertIsNone(result['error']);self.assertEqual(result['result'],{'text':'fixture'})
        self.assertIn('multipart/form-data; boundary=Zaskia',captured['type'])
        self.assertIn(b'name="model"',captured['data']);self.assertIn(b'whisper',captured['data'])
        self.assertIn(data,captured['data']);self.assertEqual(source.read_bytes(),data)
    def test_multipart_rejects_header_injection_before_sending_body(self):
        source=self.root/'input.wav';source.write_bytes(b'fixture')
        started=self.core.call('mediaHttp.start',url='http://127.0.0.1:1/',method='POST',allowed=True,
            upload={'path':str(source),'key':'bad\r\nname','fields':{}})
        self.ids.append(started['id']);self.assertEqual(self.wait(started['id'])['error'],'media_upload_field')
if __name__=='__main__':unittest.main()
