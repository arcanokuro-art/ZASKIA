"""CI-only Apache-2.0 model fixture, never shipped in application packages."""
import hashlib,json,pathlib,urllib.request,time
from rust_core_client import Core
repo='Qwen/Qwen2.5-0.5B-Instruct-GGUF'
revision='9217f5db79a29953eb74d5343926648285ec7e67'
filename='qwen2.5-0.5b-instruct-q4_k_m.gguf'
with urllib.request.urlopen(f'https://huggingface.co/api/models/{repo}/tree/{revision}',timeout=60) as r:
    entries=json.load(r)
entry=next(e for e in entries if e['path']==filename)
expected=entry['lfs']['oid'];size=entry['size']
if size>600*1024*1024:raise ValueError('fixture size unexpectedly large')
target=pathlib.Path('build/agent-fixture.gguf');target.parent.mkdir(exist_ok=True)
# Exercise the same native HTTPS/redirect/resume/hash path used by the app.
core=Core();partial=target.with_suffix('.native.part').resolve()
job=core.call('transfer.start',url=f'https://huggingface.co/{repo}/resolve/{revision}/{filename}',
              path=str(partial),expectedSize=size,sha=expected,gguf=True)['id']
try:
    deadline=time.monotonic()+900
    while True:
        status=core.call('transfer.poll',id=job)
        if status['done']:
            if status['phase']!='completed':raise RuntimeError('Native fixture transfer: '+str(status['error']))
            break
        if time.monotonic()>deadline:raise TimeoutError('Native fixture transfer exceeded CI deadline')
        time.sleep(.05)
finally:
    status=core.call('transfer.poll',id=job)
    if not status['done']:
        core.call('transfer.cancel',id=job)
        deadline=time.monotonic()+30
        while not core.call('transfer.poll',id=job)['done']:
            if time.monotonic()>deadline:raise TimeoutError('Native fixture cancellation did not finish')
            time.sleep(.05)
    core.call('transfer.release',id=job)
partial.replace(target)
# Independently check bytes on disk instead of trusting only the ABI status.
digest=hashlib.sha256();written=0
with target.open('rb') as source:
    while chunk:=source.read(1024*1024):
        written+=len(chunk);digest.update(chunk)
if written!=size or digest.hexdigest()!=expected:raise ValueError('fixture verification failed')
pathlib.Path('build/agent-fixture.json').write_text(json.dumps({'repo':repo,'revision':revision,'filename':filename,'sha256':expected,'bytes':size,'license':'apache-2.0','redistributed':False,'downloadTransport':'Rust HTTPS with independent disk hash'},indent=2)+'\n')
print(f'Verified CI-only GGUF: {written} bytes, sha256={expected}')
