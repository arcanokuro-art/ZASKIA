"""CI-only Apache-2.0 model fixture, never shipped in application packages."""
import hashlib,json,pathlib,urllib.request
repo='Qwen/Qwen2.5-0.5B-Instruct-GGUF'
revision='9217f5db79a29953eb74d5343926648285ec7e67'
filename='qwen2.5-0.5b-instruct-q4_k_m.gguf'
with urllib.request.urlopen(f'https://huggingface.co/api/models/{repo}/tree/{revision}',timeout=60) as r:
    entries=json.load(r)
entry=next(e for e in entries if e['path']==filename)
expected=entry['lfs']['oid'];size=entry['size']
if size>600*1024*1024:raise ValueError('fixture size unexpectedly large')
target=pathlib.Path('build/agent-fixture.gguf');target.parent.mkdir(exist_ok=True)
digest=hashlib.sha256();written=0
with urllib.request.urlopen(f'https://huggingface.co/{repo}/resolve/{revision}/{filename}',timeout=90) as source,target.open('wb') as out:
    while chunk:=source.read(1024*1024):
        written+=len(chunk)
        if written>size:raise ValueError('fixture size exceeded')
        digest.update(chunk);out.write(chunk)
if written!=size or digest.hexdigest()!=expected:raise ValueError('fixture verification failed')
pathlib.Path('build/agent-fixture.json').write_text(json.dumps({'repo':repo,'revision':revision,'filename':filename,'sha256':expected,'bytes':size,'license':'apache-2.0','redistributed':False},indent=2)+'\n')
print(f'Verified CI-only GGUF: {written} bytes, sha256={expected}')
