"""Production Rust MCP transport with local HTTP and SSE fixtures."""
import json,time,threading,tempfile,unittest
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from rust_core_client import Core
class McpTests(unittest.TestCase):
 def setUp(self):
  self.core=Core();self.ids=[];self.gate=threading.Event();self.servers=[]
 def tearDown(self):
  self.gate.set()
  for ident in self.ids:
   self.core.call('mcpHttp.cancel',id=ident);self.wait(ident);self.core.call('mcpHttp.release',id=ident)
  for server in self.servers:server.shutdown();server.server_close()
 def server(self,action):
  class Handler(BaseHTTPRequestHandler):
   def log_message(self,*args):pass
   def do_POST(h):
    h.rfile.read(int(h.headers.get('Content-Length',0)))
    try:action(h)
    except ConnectionError:pass
  server=ThreadingHTTPServer(('127.0.0.1',0),Handler);server.daemon_threads=True
  threading.Thread(target=server.serve_forever,daemon=True).start();self.servers.append(server)
  return f'http://127.0.0.1:{server.server_port}/mcp'
 def start(self,url,**fields):
  ident=self.core.call('mcpHttp.start',address=url,method='tools/list',params={},requestId=1,allowNetwork=True,**fields)['id'];self.ids.append(ident);return ident
 def wait(self,ident):
  packets=[];deadline=time.monotonic()+5
  while time.monotonic()<deadline:
   value=self.core.call('mcpHttp.poll',id=ident);packets.extend(value['packets'])
   if value['done']:return {**value,'packets':packets}
   time.sleep(.01)
  self.fail('MCP worker did not stop')
 @staticmethod
 def response(h,body,kind='application/json',**headers):
  h.send_response(200);h.send_header('Content-Type',kind)
  for key,value in headers.items():h.send_header(key,value)
  h.end_headers();h.wfile.write(body);h.wfile.flush()
 def test_network_denied_before_connecting(self):
  with self.assertRaisesRegex(RuntimeError,'network-denied'):
   self.core.call('mcpHttp.start',address='http://127.0.0.1:1',method='tools/list',params={},requestId=1,allowNetwork=False)
 def test_json_result_and_session(self):
  url=self.server(lambda h:self.response(h,b'{"jsonrpc":"2.0","id":1,"result":{"tools":[]}}',**{'Mcp-Session-Id':'session-123'}))
  result=self.wait(self.start(url));self.assertIsNone(result['error']);self.assertEqual(result['packets'][0],{'session':'session-123','result':{'tools':[]}})
 def test_sse_ignores_priming_and_server_requests_and_returns_before_eof(self):
  def respond(h):
   self.response(h,b'data: \n\ndata: {"jsonrpc":"2.0","id":1,"method":"sampling/createMessage"}\n\ndata: {"jsonrpc":"2.0","id":1,"result":{"tools":[]}}\n\n','text/event-stream')
   self.gate.wait(10)
  result=self.wait(self.start(self.server(respond)));self.assertIsNone(result['error']);self.assertEqual(result['packets'][0]['result'],{'tools':[]})
 def test_wrong_id_and_oversize_body_fail(self):
  for body,code in [(b'{"jsonrpc":"2.0","id":2,"result":{}}','mcp-rpc'),(b'x'*65537,'mcp-response-limit')]:
   result=self.wait(self.start(self.server(lambda h,body=body:self.response(h,body))))
   self.assertEqual(result['error'],code)
 def test_cancel_during_headers_stops_owned_request(self):
  entered=threading.Event()
  def respond(h):entered.set();self.gate.wait(10);self.response(h,b'{}')
  ident=self.start(self.server(respond));self.assertTrue(entered.wait(3));clock=time.monotonic()
  self.core.call('mcpHttp.cancel',id=ident);self.assertEqual(self.wait(ident)['error'],'mcp-cancelled');self.assertLess(time.monotonic()-clock,3)
if __name__=='__main__':unittest.main(verbosity=2)
