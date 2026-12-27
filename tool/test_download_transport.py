"""Real HTTP/TLS/file regressions through the application's production Rust ABI."""
import hashlib
import json
import os
from pathlib import Path
import ssl
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from rust_core_client import Core


class TransportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core = Core()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='zaskia-transport-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.ids = []
        self.release = threading.Event()
        self.addCleanup(self.release.set)
        self.addCleanup(self.clean_jobs)

    def clean_jobs(self):
        self.release.set()
        for ident in self.ids:
            try:
                self.core.call('transfer.cancel', id=ident)
                self.wait(ident)
                self.core.call('transfer.release', id=ident)
            except RuntimeError:
                pass

    def server(self, action, tls=False):
        class Handler(BaseHTTPRequestHandler):
            protocol_version = 'HTTP/1.1'
            def log_message(self, *args): pass
            def do_GET(self):
                try: action(self)
                except (ConnectionError, ssl.SSLError): pass
            do_POST = do_GET
            do_DELETE = do_GET
        server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
        server.daemon_threads = True
        if tls:
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            fixtures = Path(__file__).parent / 'fixtures' / 'tls'
            context.load_cert_chain(fixtures / 'localhost-cert.pem', fixtures / 'localhost-key.pem')
            server.socket = context.wrap_socket(server.socket, server_side=True)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        def close():
            self.release.set()
            server.shutdown(); server.server_close(); thread.join(timeout=2)
        self.addCleanup(close)
        return f'{"https" if tls else "http"}://127.0.0.1:{server.server_port}/file'

    def start(self, url, file=None, **options):
        result = self.core.call('transfer.start', url=url,
                                path=str(file or self.root / 'model.part'), **options)
        self.ids.append(result['id'])
        return result['id']

    def wait(self, ident, predicate=lambda p:p['done'], timeout=15):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = self.core.call('transfer.poll', id=ident)
            if predicate(status): return status
            time.sleep(.01)
        self.fail(f'transfer did not reach expected state: {status}')

    @staticmethod
    def body(request, data, status=200, **headers):
        request.send_response(status)
        request.send_header('Content-Length', str(len(data)))
        for name, value in headers.items(): request.send_header(name.replace('_','-'), value)
        request.end_headers(); request.wfile.write(data); request.wfile.flush()

    def test_resume_verifies_hash_and_magic_without_sending_file_bytes_over_abi(self):
        data = b'GGUF-native-streaming-model'
        file = self.root/'model.part'; file.write_bytes(data[:4])
        ranges = []
        def respond(r):
            ranges.append(r.headers.get('Range'))
            self.body(r, data[4:], 206, Content_Range=f'bytes 4-{len(data)-1}/{len(data)}')
        ident = self.start(self.server(respond), file, expectedSize=len(data),
                           sha=hashlib.sha256(data).hexdigest().upper(), gguf=True)
        status = self.wait(ident)
        self.assertEqual(status['phase'], 'completed')
        self.assertEqual(file.read_bytes(), data)
        self.assertEqual(ranges, ['bytes=4-'])
        self.assertNotIn('path', status)
        self.assertLess(len(json.dumps(status)), 512)

    def test_ignored_range_restarts_and_unknown_length_streams(self):
        file = self.root/'model.part'; file.write_bytes(b'GGUF-old')
        data = b'GGUF-complete'
        ident = self.start(self.server(lambda r:self.body(r,data)), file, gguf=True)
        self.assertEqual(self.wait(ident)['phase'], 'completed')
        self.assertEqual(file.read_bytes(), data)
        file2 = self.root/'unknown.part'
        def chunked(r):
            r.send_response(200);r.send_header('Transfer-Encoding','chunked');r.end_headers()
            for part in [b'GGUF',b'chunked']:
                r.wfile.write(f'{len(part):x}\r\n'.encode()+part+b'\r\n');r.wfile.flush()
            r.wfile.write(b'0\r\n\r\n');r.wfile.flush()
        ident = self.start(self.server(chunked), file2, gguf=True)
        status=self.wait(ident)
        self.assertEqual(status['phase'],'completed');self.assertEqual(status['total'],11)
        self.assertEqual(file2.read_bytes(),b'GGUFchunked')

    def test_bad_headers_and_disk_budget_preserve_partial(self):
        file = self.root/'model.part';file.write_bytes(b'GGUF')
        for headers in [{'Content_Range':'bytes 4-8/8'},
                        {'Content_Range':'bytes 4-6/8'},
                        {'Content_Range':'bytes 4-7/8','Content_Encoding':'gzip'}]:
            with self.subTest(headers=headers):
                url = self.server(lambda r,h=headers:self.body(r,b'data',206,**h))
                ident=self.start(url,file,expectedSize=8)
                self.assertEqual(self.wait(ident)['phase'],'failed')
                self.assertEqual(file.read_bytes(),b'GGUF')
        url = self.server(lambda r:self.body(r,b'data',206,Content_Range='bytes 4-7/8'))
        ident=self.start(url,file,expectedSize=8,freeBytes=0)
        self.assertEqual(self.wait(ident)['error'],'transfer_no_space')
        self.assertEqual(file.read_bytes(),b'GGUF')
        def unknown(r):
            r.send_response(200);r.send_header('Transfer-Encoding','chunked');r.end_headers()
            r.wfile.write(b'4\r\ndata\r\n0\r\n\r\n');r.wfile.flush()
        ident=self.start(self.server(unknown),file,freeBytes=0)
        self.assertEqual(self.wait(ident)['error'],'transfer_no_space')
        self.assertEqual(file.read_bytes(),b'GGUF')

    def test_overlong_chunked_response_rolls_back_even_after_reaching_expected_size(self):
        file=self.root/'model.part';file.write_bytes(b'GGUF')
        def respond(r):
            r.send_response(206);r.send_header('Content-Range','bytes 4-7/8')
            r.send_header('Transfer-Encoding','chunked');r.end_headers()
            r.wfile.write(b'4\r\ndata\r\n');r.wfile.flush();time.sleep(.1)
            r.wfile.write(b'1\r\nx\r\n0\r\n\r\n');r.wfile.flush()
        ident=self.start(self.server(respond),file,expectedSize=8)
        self.assertEqual(self.wait(ident)['error'],'transfer_exceeded')
        self.assertEqual(file.read_bytes(),b'GGUF')

    def test_cancel_during_headers_returns_without_waiting_for_server(self):
        started=threading.Event()
        def respond(r):
            started.set();self.release.wait(10)
            self.body(r,b'GGUF')
        ident=self.start(self.server(respond),expectedSize=4)
        self.assertTrue(started.wait(5))
        with self.assertRaisesRegex(RuntimeError,'transfer_busy'):
            self.core.call('transfer.release',id=ident)
        begin=time.monotonic();self.core.call('transfer.cancel',id=ident)
        status=self.wait(ident,timeout=3)
        self.assertEqual(status['phase'],'cancelled')
        self.assertLess(time.monotonic()-begin,3)
        self.assertFalse((self.root/'model.part').exists())

    def test_one_writer_per_canonical_target_and_cancelled_partial_can_resume(self):
        file=self.root/'model.part';file.write_bytes(b'GGUF')
        started=threading.Event();data=b'GGUF123456789abc'
        def first(r):
            r.send_response(206);r.send_header('Content-Range','bytes 4-15/16')
            r.send_header('Content-Length','12');r.end_headers()
            r.wfile.write(data[4:8]);r.wfile.flush();started.set();self.release.wait(10)
        url=self.server(first)
        ident=self.start(url,file,expectedSize=16)
        self.assertTrue(started.wait(5));self.wait(ident,lambda p:p['received']>=8)
        with self.assertRaisesRegex(RuntimeError,'transfer_busy'):
            self.start(url,self.root/'./model.part',expectedSize=16)
        self.core.call('transfer.cancel',id=ident)
        self.assertEqual(self.wait(ident)['phase'],'cancelled')
        saved=file.read_bytes();self.assertEqual(saved,data[:8])
        def resume(r):
            offset=int(r.headers['Range'].split('=')[1].split('-')[0])
            self.body(r,data[offset:],206,Content_Range=f'bytes {offset}-15/16')
        retry=self.start(self.server(resume),file,expectedSize=16,sha=hashlib.sha256(data).hexdigest())
        self.assertEqual(self.wait(retry)['phase'],'completed');self.assertEqual(file.read_bytes(),data)

    def test_hard_link_alias_cannot_bypass_the_native_file_lock(self):
        file=self.root/'model.part';file.write_bytes(b'GGUF')
        alias=self.root/'alias.part'
        try:os.link(file,alias)
        except OSError:self.skipTest('Host does not permit hard links')
        started=threading.Event()
        def first(r):
            r.send_response(206);r.send_header('Content-Range','bytes 4-15/16')
            r.send_header('Content-Length','12');r.end_headers()
            r.wfile.write(b'1234');r.wfile.flush();started.set();self.release.wait(10)
        ident=self.start(self.server(first),file,expectedSize=16)
        self.assertTrue(started.wait(5));self.wait(ident,lambda p:p['received']>=8)
        def second(r):self.body(r,b'56789abc',206,Content_Range='bytes 8-15/16')
        other=self.start(self.server(second),alias,expectedSize=16)
        self.assertEqual(self.wait(other)['error'],'transfer_busy')
        # Windows mandatory byte locks prohibit independent reads while active.
        self.core.call('transfer.cancel',id=ident);self.wait(ident)
        self.assertEqual(file.read_bytes(),b'GGUF1234')

    def test_same_size_edit_or_replacement_during_headers_is_not_overwritten(self):
        for replacement in [False,True]:
            with self.subTest(replacement=replacement):
                file=self.root/('replace.part' if replacement else 'edit.part');file.write_bytes(b'GGUF')
                before=file.stat();started=threading.Event();release=threading.Event()
                self.addCleanup(release.set)
                def respond(r):
                    started.set();release.wait(10)
                    self.body(r,b'data',206,Content_Range='bytes 4-7/8')
                ident=self.start(self.server(respond),file,expectedSize=8)
                self.assertTrue(started.wait(5))
                if replacement:
                    other=self.root/'replacement';other.write_bytes(b'EDIT')
                    os.utime(other,ns=(before.st_atime_ns,before.st_mtime_ns))
                    os.replace(other,file)
                else:
                    file.write_bytes(b'EDIT')
                    # Equal size and preserved timestamp must still detect an edit.
                    os.utime(file,ns=(before.st_atime_ns,before.st_mtime_ns))
                release.set()
                self.assertEqual(self.wait(ident)['error'],'transfer_conflict')
                self.assertEqual(file.read_bytes(),b'EDIT')

    def test_invalid_metadata_precedes_any_file_or_network_mutation(self):
        file=self.root/'model.part';file.write_bytes(b'GGUF')
        for options in [dict(sha='bad'),dict(sha=3),dict(expectedSize=-1)]:
            with self.assertRaises(RuntimeError):self.start('http://127.0.0.1:1',file,**options)
            self.assertEqual(file.read_bytes(),b'GGUF')
        for url in ['file:///etc/passwd','ftp://127.0.0.1/file','http://user:pass@127.0.0.1/file']:
            with self.assertRaisesRegex(RuntimeError,'transfer_invalid_url'):self.start(url,file)
            self.assertEqual(file.read_bytes(),b'GGUF')

    def test_corrupt_hash_and_wrong_magic_are_deleted_and_empty_file_is_created(self):
        data=b'GGUFdata'
        url=self.server(lambda r:self.body(r,data))
        ident=self.start(url,expectedSize=8,sha='0'*64)
        self.assertEqual(self.wait(ident)['error'],'transfer_hash_mismatch')
        self.assertFalse((self.root/'model.part').exists())
        ident=self.start(self.server(lambda r:self.body(r,b'not-gguf')),gguf=True)
        self.assertEqual(self.wait(ident)['error'],'transfer_not_gguf')
        self.assertFalse((self.root/'model.part').exists())
        file=self.root/'model.part';file.write_bytes(b'oversized')
        ident=self.start(self.server(lambda r:self.body(r,b'')),expectedSize=0)
        self.assertEqual(self.wait(ident)['phase'],'completed');self.assertEqual(file.read_bytes(),b'')

    def test_redirects_work_but_loops_are_bounded(self):
        target=self.server(lambda r:self.body(r,b'GGUF'))
        def redirect(r):
            r.send_response(302);r.send_header('Location',target);r.send_header('Content-Length','0');r.end_headers()
        ident=self.start(self.server(redirect),expectedSize=4,gguf=True)
        self.assertEqual(self.wait(ident)['phase'],'completed')
        loop_url=''
        def loop(r):
            r.send_response(302);r.send_header('Location',loop_url);r.send_header('Content-Length','0');r.end_headers()
        loop_url=self.server(loop)
        ident=self.start(loop_url,self.root/'loop.part')
        self.assertEqual(self.wait(ident)['error'],'transfer_network')
        self.assertFalse((self.root/'loop.part').exists())

    def test_tls_validation_cannot_be_disabled_by_request_data(self):
        url=self.server(lambda r:self.body(r,b'GGUF'),tls=True)
        file=self.root/'model.part';file.write_bytes(b'GGUF')
        ident=self.start(url,file,expectedSize=8,acceptInvalidCertificates=True)
        self.assertEqual(self.wait(ident)['error'],'transfer_network')
        self.assertEqual(file.read_bytes(),b'GGUF')

    def test_symlink_destinations_do_not_modify_their_targets(self):
        target=self.root/'keep';target.write_bytes(b'Keep this')
        link=self.root/'model.part'
        try:link.symlink_to(target)
        except OSError:self.skipTest('Host does not permit symlink creation')
        with self.assertRaisesRegex(RuntimeError,'transfer_io'):
            self.start('http://127.0.0.1:1',link)
        self.assertEqual(target.read_bytes(),b'Keep this')


if __name__=='__main__':unittest.main(verbosity=2)
