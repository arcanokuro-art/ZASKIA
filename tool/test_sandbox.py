"""Sandbox policy and, where supported, actual isolated process regressions."""
import os
from pathlib import Path
import tempfile
import time
import unittest
from rust_core_client import Core

class SandboxTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.core=Core()
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(prefix='zaskia-sandbox-');self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve()
        self.cap=self.core.call('workspace.open',path=str(self.root))
        self.ids=[];self.addCleanup(self.release)
    def release(self):
        for ident in self.ids:
            try:
                self.core.call('sandbox.cancel',id=ident);self.wait(ident)
                self.core.call('sandbox.release',id=ident)
            except RuntimeError:pass
    def start(self,**values):
        result=self.core.call('sandbox.start',**self.cap,executable='/usr/bin/bwrap',**values)
        self.ids.append(result['id']);return result['id']
    def wait(self,ident,timeout=10):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            value=self.core.call('sandbox.poll',id=ident)
            if value['done']:return value
            time.sleep(.01)
        self.fail('Sandbox did not stop within deadline')
    def supported(self):
        probe=self.wait(self.start(probe=True))
        if probe['result'] is not True:self.skipTest('Kernel/host does not permit bubblewrap namespaces; no unsandboxed fallback')
    def test_policy_preserves_network_environment_and_workspace_isolation(self):
        args=self.core.call('sandbox.arguments',**self.cap,program='/usr/bin/git',arguments=['diff'])
        for flag in ['--die-with-parent','--new-session','--unshare-all','--clearenv','--tmpfs']:self.assertIn(flag,args)
        self.assertNotIn('--share-net',args)
        bind=args.index('--bind');self.assertEqual(args[bind+1:bind+3],[str(self.root),'/work'])
        self.assertEqual(args[-3:],['--','/usr/bin/git','diff'])
        envs=[args[i+1:i+3] for i,x in enumerate(args) if x=='--setenv']
        self.assertEqual(envs,[['PATH','/usr/bin:/bin'],['HOME','/tmp'],['LANG','C.UTF-8']])
    def test_approval_command_arguments_and_root_identity_are_checked(self):
        with self.assertRaisesRegex(RuntimeError,'sandbox-approval'):
            self.start(program='/usr/bin/true',arguments=[])
        for program,args in [('/tmp/evil',[]),('/usr/bin/echo',['x']*41),('/usr/bin/echo',['x'*2049]),('/usr/bin/echo',['\0'])]:
            with self.assertRaises(RuntimeError):self.core.call('sandbox.arguments',**self.cap,program=program,arguments=args)
        moved=self.root.with_name(self.root.name+'-old');self.root.rename(moved);self.root.mkdir()
        self.addCleanup(lambda:moved.rmdir())
        with self.assertRaisesRegex(RuntimeError,'workspace-changed'):
            self.core.call('sandbox.arguments',**self.cap,program='/usr/bin/true',arguments=[])
    def test_missing_sandbox_never_executes_a_host_command(self):
        result=self.core.call('sandbox.start',**self.cap,executable=str(self.root/'missing'),probe=True)
        self.ids.append(result['id']);self.assertFalse(self.wait(result['id'])['result'])
        result=self.core.call('sandbox.start',**self.cap,executable=str(self.root/'missing'),approved=True,program='/usr/bin/touch',arguments=['should-not-exist'])
        self.ids.append(result['id']);self.assertEqual(self.wait(result['id'])['error'],'sandbox-unavailable')
        self.assertFalse((self.root/'should-not-exist').exists())
    @unittest.skipUnless(os.name=='posix' and Path('/usr/bin/bwrap').exists(),'Linux bubblewrap')
    def test_actual_isolated_command_has_only_explicit_environment(self):
        self.supported()
        result=self.wait(self.start(approved=True,program='/usr/bin/env',arguments=[]))
        self.assertIsNone(result['error']);value=result['result']
        self.assertEqual(value['exitCode'],0);self.assertEqual(value['network'],False)
        env=dict(line.split('=',1) for line in value['stdout'].splitlines())
        # Bubblewrap derives PWD from --chdir; it is not inherited host data.
        self.assertEqual(env.pop('PWD', '/work'), '/work')
        self.assertEqual(env,dict(PATH='/usr/bin:/bin',HOME='/tmp',LANG='C.UTF-8'))
    @unittest.skipUnless(os.name=='posix' and Path('/usr/bin/bwrap').exists(),'Linux bubblewrap')
    def test_output_limit_and_cancellation_stop_owned_process(self):
        self.supported()
        result=self.wait(self.start(approved=True,program='/usr/bin/yes',arguments=['bounded']))
        self.assertTrue(result['result']['limited']);self.assertLessEqual(len(result['result']['stdout'].encode())+len(result['result']['stderr'].encode()),32768)
        ident=self.start(approved=True,program='/usr/bin/sleep',arguments=['30'])
        self.core.call('sandbox.cancel',id=ident)
        self.assertEqual(self.wait(ident)['error'],'workspace-cancelled')
        self.core.call('sandbox.release',id=ident);self.ids.remove(ident)
        with self.assertRaisesRegex(RuntimeError,'sandbox-state'):self.core.call('sandbox.poll',id=ident)

if __name__=='__main__':unittest.main()
