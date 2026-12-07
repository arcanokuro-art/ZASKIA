"""Real GGUF inference through the production Rust local-provider ABI.
Does not certify vLLM/ExLlama/MLX: the backend in this check is llama.cpp.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import socket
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
profile={'provider':'openai_local','address':f'http://127.0.0.1:{port}/v1','allowLocalHttp':True}
log=Path('build/rust-provider-gguf.log');log.parent.mkdir(parents=True,exist_ok=True)
with log.open('w') as output:
    process=subprocess.Popen([str(Path(args.engine).resolve()),'--model',str(model),'--alias','zaskia-real-gguf','--host','127.0.0.1','--port',str(port),'--ctx-size','512','--n-gpu-layers','0','--threads','2','--no-webui'],stdout=output,stderr=subprocess.STDOUT)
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
print(json.dumps(report))
