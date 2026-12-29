"""Ollama regressions through the production Rust ABI and real sockets."""
import json
import threading
import time
import unittest
import test_download_transport as transport
from rust_core_client import Core

class OllamaTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.core=Core()
    setUp=transport.TransportTests.setUp
    server=transport.TransportTests.server
    body=staticmethod(transport.TransportTests.body)
    def start(self,url,**options):
        config={'url':url,'method':'POST','stream':True,'timeoutSeconds':5,**options}
        value=self.core.call('ollama.start',**config)
        self.ids.append(value['id']);return value['id']
    def wait(self,ident,timeout=15):
        packets=[];deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            value=self.core.call('ollama.poll',id=ident);packets.extend(value['packets'])
            if value['done']:return {**value,'packets':packets}
            time.sleep(.01)
        self.fail('Ollama worker did not terminate')
    def clean_jobs(self):
        self.release.set()
        for ident in self.ids:
            try:
                self.core.call('ollama.cancel',id=ident);self.wait(ident);self.core.call('ollama.release',id=ident)
            except RuntimeError:pass
    def test_json_request_preserves_order_and_unicode_without_rewriting_schema(self):
        seen=[]
        def respond(r):
            seen.append(json.loads(r.rfile.read(int(r.headers['Content-Length']))))
            self.body(r,'{"models":[{"name":"日本語"}]}'.encode())
        body={'format':{'properties':{'type':{},'tool':{},'arguments':{},'reason':{}}}}
        ident=self.core.call('ollama.start',url=self.server(respond),method='POST',body=body,stream=False,timeoutSeconds=5)['id'];self.ids.append(ident)
        result=self.wait(ident);self.assertIsNone(result['error']);self.assertEqual(result['packets'],[{'models':[{'name':'日本語'}]}])
        self.assertEqual(list(seen[0]['format']['properties']),['type','tool','arguments','reason'])
    def test_ndjson_handles_split_utf8_crlf_blank_lines_and_final_line_without_newline(self):
        content=('\r\n'+json.dumps({'message':{'content':'Hola 😀 日本語'},'done':False},ensure_ascii=False)+'\r\n'+json.dumps({'done':True})).encode()
        def respond(r):
            r.send_response(200);r.send_header('Content-Length',str(len(content)));r.end_headers()
            for byte in content:r.wfile.write(bytes([byte]));r.wfile.flush()
        result=self.wait(self.start(self.server(respond),requireDone=True));self.assertIsNone(result['error'])
        self.assertEqual(result['packets'][0]['message']['content'],'Hola 😀 日本語');self.assertTrue(result['packets'][-1]['done'])
    def test_invalid_truncated_backend_and_oversize_streams_never_complete_successfully(self):
        cases=[(b'not json\n','ollama-json'),(b'[]\n','ollama-json'),(b'{"error":"private backend details"}\n','ollama-backend-error'),(b'{"message":{"content":"partial"},"done":false}\n','ollama-interrupted'),(b'X'*1_048_577,'ollama-output-limit')]
        for content,error in cases:
            with self.subTest(error=error):
                self.assertEqual(self.wait(self.start(self.server(lambda r,data=content:self.body(r,data)),requireDone=True))['error'],error)
    def test_http_errors_and_redirects_are_not_followed(self):
        followed=[];destination=self.server(lambda r:followed.append(True))
        result=self.wait(self.start(self.server(lambda r:self.body(r,b'',302,Location=destination))))
        self.assertEqual(result['error'],'ollama-http-302');self.assertEqual(followed,[])
        result=self.wait(self.start(self.server(lambda r:self.body(r,b'private details',503))))
        self.assertEqual(result['error'],'ollama-http-503')
    def test_header_cancellation_releases_worker_before_server_responds(self):
        entered=threading.Event()
        def respond(r):entered.set();self.release.wait(10);self.body(r,b'{"done":true}\n')
        ident=self.start(self.server(respond));self.assertTrue(entered.wait(5))
        with self.assertRaisesRegex(RuntimeError,'ollama-busy'):self.core.call('ollama.release',id=ident)
        clock=time.monotonic();self.core.call('ollama.cancel',id=ident)
        self.assertEqual(self.wait(ident)['error'],'ollama-cancelled');self.assertLess(time.monotonic()-clock,3)
    def test_bounded_queue_drains_in_order_instead_of_dropping_packets(self):
        count=450;content=b''.join((json.dumps({'i':i,'message':{'content':'x'*20000},'done':i==count-1})+'\n').encode() for i in range(count))
        ident=self.start(self.server(lambda r:self.body(r,content)),requireDone=True)
        time.sleep(.1)
        result=self.wait(ident);self.assertIsNone(result['error']);self.assertEqual([v['i'] for v in result['packets']],list(range(count)))
    def test_absolute_timeout_stops_a_backend_that_keeps_sending_partial_output(self):
        def respond(r):
            r.send_response(200);r.send_header('Transfer-Encoding','chunked');r.end_headers()
            for _ in range(30):
                data=b'{"done":false}\n'
                r.wfile.write(f'{len(data):x}\r\n'.encode()+data+b'\r\n');r.wfile.flush()
                time.sleep(.15)
        result=self.wait(self.start(self.server(respond),timeoutSeconds=1,requireDone=True))
        self.assertEqual(result['error'],'ollama-timeout');self.assertGreater(len(result['packets']),0)
    def test_pull_progress_does_not_require_chat_done_and_empty_json_response_is_allowed(self):
        result=self.wait(self.start(self.server(lambda r:self.body(r,b'{"status":"success"}\n'))))
        self.assertIsNone(result['error']);self.assertEqual(result['packets'],[{'status':'success'}])
        ident=self.core.call('ollama.start',url=self.server(lambda r:self.body(r,b'')),method='DELETE',stream=False,timeoutSeconds=5)['id'];self.ids.append(ident)
        self.assertEqual(self.wait(ident)['packets'],[{}])
    def test_runtime_state_is_atomic_validated_and_does_not_store_api_keys(self):
        path=self.root/'runtime.json'
        expected={'address':'http://127.0.0.1:11434','model':'prueba','useLocal':False,'localPath':'','providerKind':'ollama'}
        saved=self.core.call('runtime.save',path=str(path),settings={**expected,'apiKey':'not-persisted'})
        self.assertEqual(saved,expected);self.assertEqual(self.core.call('runtime.read',path=str(path)),expected)
        self.assertNotIn('not-persisted',path.read_text())
        before=path.read_bytes()
        with self.assertRaisesRegex(RuntimeError,'runtime-settings-invalid'):
            self.core.call('runtime.save',path=str(path),settings={'useLocal':'yes'})
        self.assertEqual(path.read_bytes(),before)
        path.write_text('{broken')
        with self.assertRaisesRegex(RuntimeError,'record_invalid_json'):self.core.call('runtime.read',path=str(path))
        self.assertEqual(path.read_text(),'{broken')
    def test_tls_validation_cannot_be_disabled_and_invalid_config_has_no_request(self):
        result=self.wait(self.start(self.server(lambda r:self.body(r,b'{}'),tls=True),acceptInvalidCertificates=True))
        self.assertEqual(result['error'],'ollama-network')
        for value in ['file:///tmp/model','http://user:password@127.0.0.1:1','http://127.0.0.1:1/#fragment']:
            with self.assertRaisesRegex(RuntimeError,'ollama-url'):self.start(value)

if __name__=='__main__':unittest.main(verbosity=2)
