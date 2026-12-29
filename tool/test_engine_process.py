"""Real owned process lifetime through the production ABI, using local fixtures."""
import os,shutil,subprocess,sys,tempfile,time,unittest,signal
from pathlib import Path
from rust_core_client import Core
@unittest.skipUnless(sys.platform.startswith('linux') and shutil.which('cc'),'Linux launcher/compiler')
class EngineProcessTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core=Core();cls.temp=tempfile.TemporaryDirectory(prefix='zaskia-managed-fixture-')
        cls.launcher=Path(cls.temp.name)/'launcher'
        subprocess.run(['cc','-O2','-Wall','-Wextra','-Werror','packaging/linux/managed-engine.c','-o',str(cls.launcher)],check=True)
    @classmethod
    def tearDownClass(cls):cls.temp.cleanup()
    def setUp(self):
        temp=tempfile.TemporaryDirectory(prefix='zaskia-managed-process-');self.addCleanup(temp.cleanup)
        self.root=Path(temp.name).resolve();self.ids=[];self.addCleanup(self.clean)
    def clean(self):
        for ident in self.ids:
            try:self.core.call('engineProcess.cancel',id=ident);self.wait(ident);self.core.call('engineProcess.release',id=ident)
            except RuntimeError:pass
    def start(self,exe,args,**extra):
        values=dict(executable=exe,arguments=args,cwd=str(self.root),cacheRoot=str(self.root),launcher=str(self.launcher),allowNetwork=True,timeoutSeconds=20)
        values.update(extra);ident=self.core.call('engineProcess.start',**values)['id'];self.ids.append(ident);return ident
    def wait(self,ident,predicate=lambda s:s['done'],timeout=8):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            state=self.core.call('engineProcess.poll',id=ident)
            if predicate(state):return state
            time.sleep(.01)
        self.fail('owned process failed to reach deadline')
    @staticmethod
    def alive(pid):
        try:return Path(f'/proc/{pid}/stat').read_text().split(') ')[1].split()[0] not in ('Z','X')
        except FileNotFoundError:return False
    def test_arguments_environment_and_capture_are_owned(self):
        code='import os,sys;print(sys.argv[1]);print(os.environ["GIT_CONFIG_GLOBAL"]);print(os.environ["PYTHONNOUSERSITE"])'
        state=self.wait(self.start(sys.executable,['-c',code,'argument with spaces'],captureAll=True))
        self.assertIsNone(state['error']);self.assertEqual(state['exitCode'],0)
        self.assertEqual(state['stdout'].splitlines(),['argument with spaces','/dev/null','1'])
    def test_cancellation_stops_only_its_owned_group(self):
        first=self.start('/bin/sleep',['30']);second=self.start('/bin/sleep',['30'])
        self.wait(first,lambda s:s['pid'] is not None);self.wait(second,lambda s:s['pid'] is not None)
        self.core.call('engineProcess.cancel',id=first)
        self.assertEqual(self.wait(first)['error'],'engine_process_cancelled')
        self.assertFalse(self.core.call('engineProcess.poll',id=second)['done'])
    def test_timeout_and_output_limits_are_not_successes(self):
        state=self.wait(self.start('/bin/sleep',['30'],timeoutSeconds=1))
        self.assertEqual(state['error'],'engine_process_timeout')
        state=self.wait(self.start(sys.executable,['-c','import sys;sys.stdout.buffer.write(b"x"*4000100)'],captureAll=True))
        self.assertEqual(state['error'],'engine_process_output_limit')
    def test_native_owner_thread_keeps_parent_death_relationship(self):
        request=dict(executable='/bin/sleep',arguments=['30'],cwd=str(self.root),cacheRoot=str(self.root),launcher=str(self.launcher),allowNetwork=True,timeoutSeconds=60)
        script='''import json,time,sys
sys.path.insert(0,TOOL_PATH)
from rust_core_client import Core
c=Core();r=REQUEST
ident=c.call('engineProcess.start',**r)['id']
while True:
 s=c.call('engineProcess.poll',id=ident)
 if s['pid'] is not None:break
 time.sleep(.01)
print(s['pid'],flush=True)
time.sleep(.2)
'''.replace('REQUEST',repr(request)).replace('TOOL_PATH',repr(str(Path(__file__).resolve().parent)))
        parent=subprocess.Popen([sys.executable,'-c',script],stdout=subprocess.PIPE,text=True)
        try:
            pid=int(parent.stdout.readline().strip());parent.wait(timeout=5)
            deadline=time.monotonic()+3
            while time.monotonic()<deadline and self.alive(pid):time.sleep(.02)
            self.assertFalse(self.alive(pid),'native managed process outlived its application')
        finally:
            if parent.poll() is None:parent.kill();parent.wait()
            parent.stdout.close()
    def test_application_death_stops_engine_and_its_helper(self):
        import json
        marker=self.root/'descendants.json'
        helper_code="import os,subprocess,time,json;from pathlib import Path;p=subprocess.Popen(['/bin/sleep','30']);Path("+repr(str(marker))+").write_text(json.dumps([os.getpid(),p.pid]));time.sleep(30)"
        request=dict(executable=sys.executable,arguments=['-c',helper_code],cwd=str(self.root),cacheRoot=str(self.root),launcher=str(self.launcher),allowNetwork=True,timeoutSeconds=60)
        script="import json,time,sys\nfrom pathlib import Path\nsys.path.insert(0,TOOL_PATH)\nfrom rust_core_client import Core\nc=Core();r=REQUEST\nident=c.call('engineProcess.start',**r)['id']\nmarker=Path(MARKER)\nwhile True:\n s=c.call('engineProcess.poll',id=ident)\n if s['done']:raise RuntimeError(s)\n if s['pid'] is not None and marker.exists():break\n time.sleep(.01)\nprint(json.dumps([s['pid']]+json.loads(marker.read_text())),flush=True)\ntime.sleep(.2)\n".replace('TOOL_PATH',repr(str(Path(__file__).resolve().parent))).replace('REQUEST',repr(request)).replace('MARKER',repr(str(marker)))
        parent=subprocess.Popen([sys.executable,'-c',script],stdout=subprocess.PIPE,text=True)
        pids=[]
        try:
            pids=json.loads(parent.stdout.readline());parent.wait(timeout=5)
            deadline=time.monotonic()+3
            while time.monotonic()<deadline and any(self.alive(pid) for pid in pids):time.sleep(.02)
            self.assertFalse(any(self.alive(pid) for pid in pids),'an engine helper outlived the application')
        finally:
            if parent.poll() is None:parent.kill();parent.wait()
            parent.stdout.close()
            for pid in pids:
                if self.alive(pid):os.kill(pid,signal.SIGKILL)
    def test_guardian_preserves_engine_exit_code_and_signal(self):
        state=self.wait(self.start(sys.executable,['-c','raise SystemExit(7)']))
        self.assertEqual(state['exitCode'],7)
        state=self.wait(self.start(sys.executable,['-c','import os,signal;os.kill(os.getpid(),signal.SIGTERM)']))
        self.assertEqual(state['exitCode'],-signal.SIGTERM)
    def test_child_does_not_inherit_blocked_or_ignored_termination(self):
        previous_handler=signal.signal(signal.SIGTERM,signal.SIG_IGN)
        previous_mask=signal.pthread_sigmask(signal.SIG_BLOCK,{signal.SIGTERM})
        try:
            ident=self.start('/bin/sleep',['30'])
            self.wait(ident,lambda s:s['pid'] is not None)
            self.core.call('engineProcess.cancel',id=ident)
            state=self.wait(ident)
            self.assertEqual(state['error'],'engine_process_cancelled')
            self.assertEqual(state['exitCode'],-signal.SIGTERM)
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK,previous_mask)
            signal.signal(signal.SIGTERM,previous_handler)
    def test_same_engine_slot_cannot_start_two_servers(self):
        ident=self.start('/bin/sleep',['30'],server=True,engineKind='comfy',timeoutSeconds=0)
        self.wait(ident,lambda s:s['pid'] is not None)
        with self.assertRaisesRegex(RuntimeError,'engine_process_busy'):
            self.start('/bin/sleep',['30'],server=True,engineKind='comfy',timeoutSeconds=0)
        self.assertFalse(self.core.call('engineProcess.poll',id=ident)['done'])
    def test_network_disabled_creates_no_job(self):
        with self.assertRaisesRegex(RuntimeError,'network_disabled'):self.core.call('engineProcess.start',allowNetwork=False)
if __name__=='__main__':unittest.main()
