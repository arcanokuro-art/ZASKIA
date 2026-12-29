"""Real workspace IO through the application's Rust C ABI."""
import hashlib,os,tempfile,time,unittest
from pathlib import Path
from rust_core_client import Core
class WorkspaceTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory(prefix='zaskia-workspace-');self.addCleanup(self.temp.cleanup)
  self.base=Path(self.temp.name).resolve();self.root=self.base/'workspace';self.root.mkdir();self.backups=self.base/'backups';self.core=Core()
  self.cap=self.core.call('workspace.open',path=str(self.root));self.ids=[];self.addCleanup(self.clean)
 def clean(self):
  for ident in self.ids:
   self.core.call('workspace.cancel',id=ident);self.wait(ident);self.core.call('workspace.release',id=ident)
 def start(self,operation,args):
  ident=self.core.call('workspace.start',**self.cap,operation=operation,arguments=args,backups=str(self.backups))['id'];self.ids.append(ident);return ident
 def wait(self,ident):
  deadline=time.monotonic()+5
  while time.monotonic()<deadline:
   state=self.core.call('workspace.poll',id=ident)
   if state['done']:return state
   time.sleep(.005)
  self.fail('Workspace worker failed to stop')
 def run_tool(self,operation,args):
  state=self.wait(self.start(operation,args))
  if state['error']:raise RuntimeError(state['error'])
  return state['result']
 def test_write_read_backup_and_conflict_preserve_neighbours(self):
  file=self.root/'note.txt';file.write_bytes(b'old');neighbour=self.root/'keep';neighbour.write_bytes(b'keep')
  with self.assertRaisesRegex(RuntimeError,'file-conflict-read-first'):self.run_tool('files.write',{'path':'note.txt','content':'bad'})
  before=self.run_tool('files.read',{'path':'note.txt'})
  result=self.run_tool('files.write',{'path':'note.txt','content':'new','expectedSha256':before['sha256']})
  self.assertTrue(result['verified']);self.assertEqual(file.read_bytes(),b'new');self.assertEqual(result['sha256'],hashlib.sha256(b'new').hexdigest())
  self.assertEqual((self.backups/before['sha256']).read_bytes(),b'old');self.assertEqual(neighbour.read_bytes(),b'keep')
  with self.assertRaisesRegex(RuntimeError,'file-conflict-read-first'):self.run_tool('files.write',{'path':'note.txt','content':'stale','expectedSha256':before['sha256']})
  self.assertEqual(file.read_bytes(),b'new');self.assertEqual(list(self.root.glob('.zaskia-tmp-*')),[])
 def test_new_file_omits_hash_and_parent_is_not_created_implicitly(self):
  with self.assertRaisesRegex(RuntimeError,'file-create-omit-hash'):self.run_tool('files.write',{'path':'new.txt','content':'x','expectedSha256':'0'*64})
  self.assertFalse((self.root/'new.txt').exists())
  with self.assertRaisesRegex(RuntimeError,'workspace-missing'):self.run_tool('files.write',{'path':'missing/new.txt','content':'x'})
  self.assertFalse((self.root/'missing').exists())
  self.run_tool('files.mkdir',{'path':'folder'});self.run_tool('files.write',{'path':'folder/new.txt','content':'Hi'})
  self.assertEqual((self.root/'folder/new.txt').read_bytes(),b'Hi')
 def test_paths_links_and_protected_names_cannot_escape(self):
  for path in ['../outside','/etc/passwd','.git/config','folder/../.git/config','.zaskia-tmp-private/content','bad\\path','bad\0path']:
   with self.subTest(path=path):
    with self.assertRaisesRegex(RuntimeError,'workspace-'):self.core.call('workspace.resolve',**self.cap,path=path,creating=True)
  outside=self.base/'outside';outside.mkdir();secret=outside/'secret';secret.write_bytes(b'keep')
  try:(self.root/'link').symlink_to(outside,target_is_directory=True)
  except OSError:self.skipTest('Host forbids symlinks')
  with self.assertRaisesRegex(RuntimeError,'workspace-link'):self.run_tool('files.write',{'path':'link/secret','content':'bad'})
  self.assertEqual(secret.read_bytes(),b'keep')
 def test_replacing_the_selected_root_invalidates_its_identity(self):
  self.root.rename(self.base/'original');self.root.mkdir()
  with self.assertRaisesRegex(RuntimeError,'workspace-changed'):self.core.call('workspace.resolve',**self.cap,path='',creating=False)
 def test_read_limit_and_unicode_pagination_are_bounded(self):
  file=self.root/'text';text='a'*3999+'😀'+'B';file.write_bytes(text.encode())
  first=self.run_tool('files.read',{'path':'text'});self.assertEqual(first['text'],'a'*3999);self.assertEqual(first['nextOffset'],3999);self.assertEqual(first['totalChars'],4002)
  second=self.run_tool('files.read',{'path':'text','offset':first['nextOffset']});self.assertEqual(second['text'],'😀B');self.assertIsNone(second['nextOffset'])
  file.write_bytes(b'x'*65537)
  with self.assertRaisesRegex(RuntimeError,'file-too-large'):self.run_tool('files.read',{'path':'text'})
  with self.assertRaisesRegex(RuntimeError,'file-too-large'):self.run_tool('files.write',{'path':'oversize','content':'界'*30000})
  self.assertFalse((self.root/'oversize').exists())
 def test_listing_search_hide_git_and_remain_bounded(self):
  (self.root/'.git').mkdir();(self.root/'.git/secret').write_bytes(b'needle');(self.root/'a.txt').write_bytes(b'one\nneedle\n')
  (self.root/'folder').mkdir();(self.root/'folder/b.txt').write_bytes(b'NEEDLE')
  listing=self.run_tool('files.list',{});self.assertNotIn('.git',[e['path'] for e in listing['entries']])
  found=self.run_tool('files.search',{'query':'needle'});self.assertEqual({m['path'] for m in found['matches']},{'a.txt','folder/b.txt'});self.assertTrue(found['bounded'])
  for i in range(110):(self.root/f'file-{i}').write_bytes(b'x')
  listing=self.run_tool('files.list',{});self.assertEqual(len(listing['entries']),100);self.assertTrue(listing['truncated'])
 def test_bad_backup_is_not_overwritten_and_prevents_replacing_the_source(self):
  file=self.root/'note';file.write_bytes(b'original');digest=hashlib.sha256(b'original').hexdigest();self.backups.mkdir();saved=self.backups/digest;saved.write_bytes(b'keep this neighbour')
  with self.assertRaisesRegex(RuntimeError,'workspace-io'):self.run_tool('files.write',{'path':'note','content':'new','expectedSha256':digest})
  self.assertEqual(file.read_bytes(),b'original');self.assertEqual(saved.read_bytes(),b'keep this neighbour')
 def test_special_files_are_rejected_without_blocking_the_worker(self):
  if os.name=='nt':self.skipTest('POSIX FIFO fixture')
  os.mkfifo(self.root/'pipe')
  with self.assertRaisesRegex(RuntimeError,'workspace-link'):self.run_tool('files.read',{'path':'pipe'})
 def test_cancelled_search_releases_the_worker_and_never_mutates_files(self):
  for i in range(250):(self.root/f'file-{i}').write_bytes(b'x'*60000)
  ident=self.start('files.search',{'query':'missing'});self.core.call('workspace.cancel',id=ident);state=self.wait(ident)
  self.assertIn(state['error'],[None,'workspace-cancelled']);self.assertEqual(len(list(self.root.iterdir())),250)
  self.assertEqual((self.root/'file-0').read_bytes(),b'x'*60000)
if __name__=='__main__':unittest.main(verbosity=2)
