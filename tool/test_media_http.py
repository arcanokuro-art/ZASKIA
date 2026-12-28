"""Real HTTP fixtures for engine JSON; no generative engine is invoked."""
import threading,time,unittest
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from rust_core_client import Core
class MediaHttpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):self.ids=[];self.release=threading.Event();self.addCleanup(self.clean)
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
if __name__=='__main__':unittest.main()
