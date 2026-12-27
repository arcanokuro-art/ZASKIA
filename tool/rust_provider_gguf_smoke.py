"""Real GGUF inference through the production Rust local-provider ABI.
Does not certify vLLM/ExLlama/MLX: the backend in this check is llama.cpp.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import socket
import sys
import queue
import threading
import tempfile
import subprocess
import time
from rust_core_client import Core

parser=argparse.ArgumentParser()
parser.add_argument('engine');parser.add_argument('model');parser.add_argument('--out',default='build/audit/rust-provider-gguf.json')
args=parser.parse_args()
model=Path(args.model).resolve()
with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
report={'backend':'llama.cpp','transport':'Rust ABI 1','format':'GGUF','realInference':False}
core=Core()
# Keep the download runtime alive in this same process before spawning the
# model engine, as happens after downloading a model in the application.
with tempfile.TemporaryDirectory(prefix='zaskia-download-runtime-') as root:
    probe=Path(root).resolve()/'ready.part';probe.write_bytes(b'GGUF')
    ident=core.call('transfer.start',url='https://127.0.0.1:1',path=str(probe),
                    expectedSize=4,sha=hashlib.sha256(b'GGUF').hexdigest(),gguf=True)['id']
    deadline=time.monotonic()+10
    try:
        while True:
            state=core.call('transfer.poll',id=ident)
            if state['done']:
                assert state['phase']=='completed',state
                break
            if time.monotonic()>deadline:raise TimeoutError('download runtime did not initialize')
            time.sleep(.01)
    finally:
        core.call('transfer.cancel',id=ident)
        if core.call('transfer.poll',id=ident)['done']:core.call('transfer.release',id=ident)
report['nativeDownloadRuntimeInitializedBeforeInference']=True
profile={'provider':'openai_local','address':f'http://127.0.0.1:{port}/v1','allowLocalHttp':True}
log=Path('build/rust-provider-gguf.log');log.parent.mkdir(parents=True,exist_ok=True)
with log.open('w') as output:
    process=subprocess.Popen([str(Path(args.engine).resolve()),'--model',str(model),'--alias','zaskia-real-gguf','--host','127.0.0.1','--port',str(port),'--ctx-size','512','--n-gpu-layers','0','--threads','2','--no-webui'],stdin=subprocess.PIPE,stdout=output,stderr=subprocess.STDOUT)
    try:
        deadline=time.monotonic()+120
        while True:
            if process.poll() is not None:raise RuntimeError('real engine exited before ready')
            try:
                ids=core.call('providers.models',**profile)
                if 'zaskia-real-gguf' in ids:break
            except RuntimeError:pass
            if time.monotonic()>deadline:raise TimeoutError('real engine did not become ready')
            time.sleep(.2)
        session=core.call('providers.start',**profile,model='zaskia-real-gguf',messages=[{'role':'user','content':'Once upon a time'}],maxTokens=16,temperature=0.0,timeoutSeconds=60)['session']
        packets=[];deadline=time.monotonic()+90
        while True:
            data=core.call('providers.poll',session=session);packets.extend(data['packets'])
            if data['finished']:break
            if time.monotonic()>deadline:
                core.call('providers.cancel',session=session);raise TimeoutError('real generation did not finish')
            time.sleep(.02)
        assert not any('error' in p for p in packets),packets
        text=''.join(p.get('message',{}).get('content','') for p in packets)
        assert text.strip() and packets[-1]['done'] is True,packets
        report.update(realInference=True,outputCharacters=len(text),outputSha256=hashlib.sha256(text.encode()).hexdigest(),backendCompletionTokens=packets[-1].get('eval_count'))
    finally:
        process.terminate()
        try:process.wait(timeout=5)
        except subprocess.TimeoutExpired:process.kill();process.wait(timeout=5)
        report['processCleanedUp']=process.poll() is not None
        out=Path(args.out);out.parent.mkdir(parents=True,exist_ok=True);out.write_text(json.dumps(report,indent=2)+'\n')
# Also exercise ownership of the actual process by the Rust native service.
try:
    loaded=core.call('native.load',executable=str(Path(args.engine).resolve()),path=str(model),threads=2,context=512)
    assert loaded['loaded'] is True
    session=core.call('native.start',messages=[{'role':'user','content':'Once upon a time'}],maxTokens=16,temperature=0.0)['session']
    packets=[];deadline=time.monotonic()+90
    while True:
        data=core.call('providers.poll',session=session);packets.extend(data['packets'])
        if data['finished']:break
        if time.monotonic()>deadline:
            core.call('native.stop');raise TimeoutError('Rust-owned native generation did not finish')
        time.sleep(.02)
    assert not any('error' in p for p in packets),packets
    text=''.join(p.get('message',{}).get('content','') for p in packets)
    assert text.strip() and packets[-1]['done'] is True,packets
    assert core.call('native.status')['loaded'] is True
    report.update(rustOwnedProcessInference=True,nativeOutputCharacters=len(text),nativeOutputSha256=hashlib.sha256(text.encode()).hexdigest())
finally:
    core.call('native.unload')
    assert core.call('native.status')['loaded'] is False
    report['rustOwnedProcessCleanedUp']=True
    Path(args.out).write_text(json.dumps(report,indent=2)+'\n')
# Verify the host-process death guard, not just an explicit unload call.
def alive(pid):
    if os.name=='nt':
        import ctypes
        kernel=ctypes.WinDLL('kernel32',use_last_error=True)
        kernel.OpenProcess.restype=ctypes.c_void_p
        kernel.GetExitCodeProcess.argtypes=[ctypes.c_void_p,ctypes.POINTER(ctypes.c_ulong)]
        kernel.CloseHandle.argtypes=[ctypes.c_void_p]
        handle=kernel.OpenProcess(0x1000,False,pid)
        if not handle:return False
        try:
            code=ctypes.c_ulong()
            if not kernel.GetExitCodeProcess(handle,ctypes.byref(code)):raise OSError('GetExitCodeProcess failed')
            return code.value==259
        finally:kernel.CloseHandle(handle)
    if sys.platform=='darwin':
        try:
            state=subprocess.check_output(['ps','-o','stat=','-p',str(pid)],text=True).strip()
            return bool(state) and not state.startswith('Z')
        except subprocess.CalledProcessError:return False
    stat=Path(f'/proc/{pid}/stat')
    try:return stat.read_text().rsplit(')',1)[1].strip().split()[0]!='Z'
    except FileNotFoundError:return False
if sys.platform.startswith('linux'):
    # The CI container's PID 1 may not reap orphaned grandchildren. Act as a
    # subreaper for our own probe tree so a terminated engine is also collected,
    # preserving the existing strict pgrep check for leaked engine processes.
    import ctypes
    libc=ctypes.CDLL(None,use_errno=True)
    if libc.prctl(36,1,0,0,0)!=0:raise OSError(ctypes.get_errno(),'PR_SET_CHILD_SUBREAPER failed')
probe=subprocess.Popen([sys.executable,str(Path(__file__).with_name('rust_native_parent_probe.py')),args.engine,str(model)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
lines=queue.Queue()
threading.Thread(target=lambda:lines.put(probe.stdout.readline()),daemon=True).start()
pid=None;engine_children=[]
try:
    status=json.loads(lines.get(timeout=120))
    assert status['ready'] is True
    pid=status['pid'];assert alive(pid)
    if sys.platform=='darwin':
        engine_children=[int(x) for x in subprocess.check_output(['pgrep','-P',str(pid)],text=True).split()]
        assert engine_children,'macOS wrapper did not own an engine child'
    probe.kill();probe.wait(timeout=10)
    deadline=time.monotonic()+10
    while alive(pid) and time.monotonic()<deadline:time.sleep(.1)
    assert not alive(pid),'engine survived its owning host process'
    for child in engine_children:
        assert not alive(child),'actual engine survived its macOS wrapper'
    report['parentDeathCleanup']=True
    if sys.platform=='darwin':report['macosEngineChildrenCleaned']=True
    if sys.platform.startswith('linux'):
        # A zombie has stopped executing, but must be waited for as well.
        collected,status=os.waitpid(pid,0)
        assert collected==pid
        report['parentDeathReaped']=True
finally:
    if probe.poll() is None:probe.kill();probe.wait(timeout=10)
    if pid is not None and alive(pid):
        os.kill(pid,9 if os.name!='nt' else 15)
        if sys.platform.startswith('linux'):os.waitpid(pid,0)
    Path(args.out).write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report))
